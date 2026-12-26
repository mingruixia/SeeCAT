function summary = run(cfg)
% RUN  Run a SeeCAT pipeline.
%   summary = seecat.run(cfg)            % config struct from seecat.config
%   summary = seecat.run('study.json')   % saved config
%
% Steps:
%   1. Fill and validate the config (seecat.config, seecat.check_config).
%   2. seecat.<pipeline>.plan(cfg) lists the units of work (BOLD runs for
%      per-subject pipelines, one unit for group pipelines) and resolves
%      folder defaults.
%   3. Each unit runs through seecat.<pipeline>.run_unit, in a parfor over
%      units when cfg.n_workers > 0. A failing unit is logged and the others
%      continue.
%   4. Writes, under <output_dir>/logs: the config, a run log and one log
%      per unit; and <output_dir>/reports/<run>_summary.tsv.
%   5. Calls seecat.<pipeline>.finish(cfg, summary, log) when the pipeline
%      has one (dataset-level outputs, e.g. the group QC page).
%
% A unit that finished before is skipped (unless cfg.overwrite is true)
% when all four hold: the same options (all fields except n_workers,
% overwrite and keep_work), the same inputs (seecat.util.input_fingerprint:
% the planned unit, e.g. its selected maps and participant values, and
% every file named in the unit or the config, such as seed images, masks
% and image covariates, by contents up to 64 MB, else by size and date), the
% same SeeCAT code (seecat.util.code_fingerprint) and every output of its
% manifest still present. Otherwise it runs again and the log says why.
% Its working folder is deleted on success unless cfg.keep_work is true;
% after a failure it is kept, so finished steps are not redone.
%
% Inputs are protected: the output folder may not be the BIDS or fMRIPrep
% folder, and a unit may not write over (or have deleted) any of its input
% files. A unit is locked while it runs (logs/locks/): a second SeeCAT
% working on the same unit of the same output folder at the same time
% fails that unit instead of mixing or deleting the first one's files.
%
% Each unit gets unit.manifest (logs/outputs/<pipeline>_<unit>.txt); the
% pipeline lists every derivative there with seecat.util.record_output
% before writing it. Completed units are held in a rollback folder under
% logs during replacement. On a caught failure, remove partial outputs
% and restore the previous manifest, files and completion marker.
%
% SUMMARY is a table: unit, status ('ok', 'skipped' or 'failed'), seconds,
% message, then the fields each unit reports (e.g. mean FD).

seecat.util.check_matlab();
cfg = seecat.config(cfg);
seecat.check_config(cfg);
p = cfg.pipeline;
[units, cfg] = feval(['seecat.' p '.plan'], cfg);
ids = {units.id};
[u, ~, k] = unique(ids);
dup = u(accumarray(k(:), 1) > 1);
if ~isempty(dup)                                  % they would share logs, work folder and outputs
    error('SeeCAT:run', ['Several inputs give the same unit %s (e.g. the same run at two ' ...
        'resolutions, or as .nii and .nii.gz); narrow the selection (space, res, task, run).'], ...
        strjoin(dup, ', '));
end

checkFolders(cfg);
logDir = fullfile(cfg.output_dir, 'logs');
if ~exist(logDir, 'dir')
    mkdir(logDir);
end
runId = newRunId(logDir, p);
[options, planned] = seecat.util.plan_fields(cfg);   % the options, without the runs the plan left out
seecat.save_config(options, fullfile(logDir, [runId '_config.json']));
mainLog = fullfile(logDir, [runId '.log']);
log = @(varargin) seecat.util.log_msg(mainLog, varargin{:});
log('SeeCAT %s, pipeline "%s", %d unit(s)', seecat.version(), p, numel(units));
log('MATLAB %s; %s', version, spmVersion());
log('Output: %s', cfg.output_dir);

if ischar(cfg.n_workers) || isstring(cfg.n_workers)  % 'auto': as many as memory allows
    [cfg.n_workers, note] = seecat.util.auto_workers(cfg, units);
    log('Parallel workers (auto): %s', note);
end
[nWorkers, poolNote] = seecat.util.start_pool(cfg.n_workers);
if ~isempty(poolNote)
    log('Parallel pool: %s', poolNote);
end
if isfield(cfg, 'qc_excluded') && ~isempty(cfg.qc_excluded)
    log('Left out by QC (reports/qc_exclusions.tsv): %s', strjoin(cfg.qc_excluded, ', '));
end
if isfield(cfg, 'few_frames') && ~isempty(cfg.few_frames)
    log('Left out: fewer than min_frames (%d) frames kept after censoring: %s', cfg.min_frames, ...
        strjoin(cfg.few_frames, ', '));
end
if isfield(cfg, 'empty_mask') && ~isempty(cfg.empty_mask)
    log('Left out: no voxel of the mask or atlas in the run (check its space and coverage): %s', ...
        strjoin(cfg.empty_mask, ', '));
end
hashCfg = rmfield(cfg, intersect(fieldnames(cfg), [{'n_workers', 'overwrite', 'keep_work'}, planned]));
cfgHash = seecat.util.hash(hashCfg);
codeHash = seecat.util.code_fingerprint();
n = numel(units);
status = cell(n, 1);
message = cell(n, 1);
seconds = nan(n, 1);
results = cell(n, 1);
outer = nWorkers;
if n == 1
    outer = 0;          % one unit (group statistics): the pool is left to the unit, e.g. TFCE permutations
end
parfor (i = 1:n, outer)
    [status{i}, message{i}, seconds(i), results{i}] = runUnit(units(i), cfg, cfgHash, codeHash, logDir, runId);
end

summary = table({units.id}', status, seconds, message, 'VariableNames', {'unit', 'status', 'seconds', 'message'});
summary = [summary, resultColumns(results)];
seecat.io.write_tsv(summary, fullfile(cfg.output_dir, 'reports', [runId '_summary.tsv']));
for i = 1:n
    if strcmp(status{i}, 'failed')
        log('%s: FAILED: %s', units(i).id, message{i});
    else
        log('%s: %s', units(i).id, status{i});
    end
end
% Optional dataset-level step of the pipeline (e.g. the group QC page)
if ~isempty(which(['seecat.' p '.finish']))
    try
        feval(['seecat.' p '.finish'], cfg, summary, log);
    catch err
        log('finish step failed: %s', err.message);
    end
end
log('Done: %d ok, %d skipped, %d failed. Logs in %s', nnz(strcmp(status, 'ok')), ...
    nnz(strcmp(status, 'skipped')), nnz(strcmp(status, 'failed')), logDir);
end

function [status, message, seconds, result] = runUnit(unit, cfg, cfgHash, codeHash, logDir, runId)
p = cfg.pipeline;
marker = fullfile(logDir, 'done', [p '_' unit.id '.json']);
unitLog = fullfile(logDir, runId, [unit.id '.log']);
log = @(varargin) seecat.util.log_msg(unitLog, ['[' unit.id '] ' varargin{1}], varargin{2:end});
planned = unit;
[~, outputKey] = seecat.util.canonical_path(cfg.output_dir);
unit.work_dir = fullfile(cfg.work_dir,seecat.util.hash(outputKey),p,unit.id);
unit.code_hash = codeHash;
unit.manifest = fullfile(logDir, 'outputs', [p '_' unit.id '.txt']);
message = '';
seconds = 0;
result = struct();

lockDir = fullfile(logDir, 'locks', [p '_' unit.id]);
[lock, holder] = seecat.util.unit_lock(lockDir, runId); %#ok<ASGLU> released when cleared
if isempty(lock)
    status = 'failed';
    message = sprintf(['Another SeeCAT run (%s) is working on this unit in the same output ' ...
        'folder; wait for it to finish, or delete %s if it is no longer running.'], holder, lockDir);
    log('%s', message);
    return
end
mapsUnit = strcmp(p,'harmonize') && ~ismember(cfg.method,{'heron','dered'});
if mapsUnit
    try
        mapLock = seecat.util.unit_lock(fullfile(logDir,'locks','shared_map_targets'),runId);
        if isempty(mapLock), error('SeeCAT:output','Another harmonization is publishing maps. Retry later.'); end
        seecat.harmonize.check_targets(unit,cfg);
    catch err
        status = 'failed';
        message = err.message;
        log('%s',message);
        return
    end
end
[inHash, inFiles] = seecat.util.input_fingerprint(planned, cfg);   % not its manifest or work folder
seecat.util.protected_inputs(inFiles);
unprotect = onCleanup(@() seecat.util.protected_inputs({})); %#ok<NASGU>

if ~cfg.overwrite && exist(marker, 'file')
    m = jsondecode(fileread(marker));
    why = '';
    if ~strcmp(m.config_hash, cfgHash)
        why = 'the options changed';
    elseif ~isfield(m, 'input_hash') || ~strcmp(m.input_hash, inHash)
        why = 'the inputs changed (files, selected maps or participant values)';
    elseif ~isfield(m, 'code_hash') || ~strcmp(m.code_hash, codeHash)
        why = 'SeeCAT''s code changed';
    else
        missing = missingOutputs(unit.manifest, cfg.output_dir);
        if ~isempty(missing)
            why = sprintf('%d output(s) are missing, e.g. %s', numel(missing), missing{1});
        elseif mapsUnit && (~isfield(m,'output_hash') || ~strcmp(m.output_hash,seecat.util.output_digest(unit.manifest,cfg.output_dir)))
            why = 'published content changed';
        end
    end
    if isempty(why)
        status = 'skipped';
        result = m.result;
        log('finished on %s with the same options and inputs; skipped', m.finished);
        return
    end
    log('finished before, but %s: running again', why);
end
t = tic;
backup = tempname(logDir);
saved = cell(0,2);
started = false;
try
    % Move within the same volume. Preserve the last complete unit until commit.
    if isfile(marker) && isfile(unit.manifest)
        files = strip(splitlines(string(fileread(unit.manifest))));
        paths = [string(marker);string(unit.manifest);fullfile(cfg.output_dir,files(files~=""))];
        mkdir(backup);
        keep = seecat.util.protected_inputs();
        root = fileKey(cfg.output_dir);
        for i = 1:numel(paths)
            f = char(paths(i));
            key = fileKey(f);
            if ~startsWith(key,[root '/']) || (i>2 && startsWith(key,[root '/logs/']))
                error('SeeCAT:output','Invalid output manifest path: %s',f);
            end
            if ~isfile(f) || ismember(key,keep), continue, end
            dst = fullfile(backup,sprintf('%08d',i));
            movefile(f,dst);
            saved(end+1,:) = {f,dst}; %#ok<AGROW>
        end
    else
        if isfile(marker), delete(marker); end
        clearOutputs(unit.manifest,cfg.output_dir);
    end
    started = true;
    if cfg.overwrite && exist(unit.work_dir, 'dir')
        rmdir(unit.work_dir, 's');
    end
    result = feval(['seecat.' p '.run_unit'], unit, cfg, log);
    if isempty(result)
        result = struct();
    end
    status = 'ok';
    seconds = toc(t);
    m = struct('unit', unit.id, 'pipeline', p, 'config_hash', cfgHash, 'input_hash', inHash, ...
        'code_hash', codeHash, 'seecat_version', seecat.version(), ...
        'finished', char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss')), ...
        'seconds', seconds, 'result', result);
    if mapsUnit, m.output_hash = seecat.util.output_digest(unit.manifest,cfg.output_dir); end
    seecat.util.write_json(marker, m);
    if ~cfg.keep_work && exist(unit.work_dir, 'dir')
        rmdir(unit.work_dir, 's');
    end
    log('finished (%.1f s)', seconds);
catch err
    status = 'failed';
    seconds = toc(t);
    message = strtok(err.message, newline);
    log('FAILED: %s', getReport(err, 'extended', 'hyperlinks', 'off'));
    if started
        if isfile(marker), delete(marker); end
        clearOutputs(unit.manifest,cfg.output_dir);
    end
    for j = size(saved,1):-1:1
        movefile(saved{j,2},saved{j,1},'f');
    end
    if ~isempty(saved), log('Restored the previous completed unit.'); end
end
if isfolder(backup)
    [ok,msg] = rmdir(backup,'s');
    if ~ok, log('Could not remove rollback folder %s: %s',backup,msg); end
end
end

function missing = missingOutputs(manifest, outDir)
% Files of a unit's output manifest that no longer exist ({'<manifest>'} without one)
if ~exist(manifest, 'file')
    missing = {manifest};
    return
end
files = strtrim(strsplit(strtrim(fileread(manifest)), newline));
files = files(~cellfun(@isempty, files));
missing = files(~cellfun(@(f) exist(fullfile(outDir, f), 'file') == 2, files));
end

function id = newRunId(logDir, p)
% <pipeline>_<yyyyMMddTHHmmss>, with _2, _3 ... when another run took that
% name: the run's log folder is created here, atomically, to claim it
base = [p '_' char(datetime('now', 'Format', 'yyyyMMdd''T''HHmmss'))];
id = base;
for k = 2:1000
    if claim(fullfile(logDir, id))
        return
    end
    id = sprintf('%s_%d', base, k);
end
error('SeeCAT:run', 'Could not create a log folder in %s.', logDir);
end

function ok = claim(d)
try
    ok = java.io.File(d).mkdir();                 % false when it exists: atomic
catch                                             % no Java
    ok = ~exist(d, 'dir') && mkdir(d);
end
end

function n = clearOutputs(manifest, outDir)
% Delete the files listed in a unit's output manifest, then the manifest;
% never one of the unit's inputs (seecat.util.protected_inputs)
n = 0;
if ~exist(manifest, 'file')
    return
end
keep = seecat.util.protected_inputs();
files = strsplit(strtrim(fileread(manifest)), newline);
for i = 1:numel(files)
    f = fullfile(outDir, strtrim(files{i}));
    if ~isempty(strtrim(files{i})) && exist(f, 'file') == 2 && ~ismember(fileKey(f), keep)
        root = fileKey(outDir);
        if ~startsWith(fileKey(f),[root '/']) || startsWith(fileKey(f),[root '/logs/'])
            error('SeeCAT:output','Invalid output path %s.',f);
        end
        delete(f);
        n = n + 1;
    end
end
delete(manifest);
end

function k = fileKey(f)
[~, k] = seecat.util.canonical_path(f);
end

function checkFolders(cfg)
% The output folder may not be the raw BIDS or the fMRIPrep folder: its
% derivatives could then take the names of input files
[~, out] = seecat.util.canonical_path(cfg.output_dir);
for f = {'bids_dir', 'fmriprep_dir'}
    if isfield(cfg, f{1}) && ~isempty(cfg.(f{1})) && strcmp(fileKey(cfg.(f{1})), out)
        error('SeeCAT:config', ['The output folder is the %s (%s); choose another one, e.g. ' ...
            'derivatives/seecat (the default when it is empty).'], strrep(f{1}, '_dir', ' folder'), cfg.(f{1}));
    end
end
end

function T = resultColumns(results)
% One column per field reported by any unit; numeric scalars stay numeric
names = {};
for i = 1:numel(results)
    names = union(names, fieldnames(results{i}), 'stable');
end
T = table();
for j = 1:numel(names)
    k = names{j};
    vals = cell(numel(results), 1);
    for i = 1:numel(results)
        if isfield(results{i}, k)
            vals{i} = results{i}.(k);
        end
    end
    if all(cellfun(@(v) isempty(v) || (isnumeric(v) && isscalar(v)) || (islogical(v) && isscalar(v)), vals))
        col = nan(numel(vals), 1);
        has = ~cellfun(@isempty, vals);
        col(has) = cellfun(@double, vals(has));
        T.(k) = col;
    else
        T.(k) = vals;
    end
end
end

function v = spmVersion()
v = 'SPM not on the path';
if exist('spm', 'file')
    try
        [name, rel] = spm('Ver');
        v = [name ' ' rel];
    catch
    end
end
end

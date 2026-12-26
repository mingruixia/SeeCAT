function [units, cfg] = plan(cfg)
% PLAN  The single unit of a group analysis: its maps and subject data.
%   [units, cfg] = seecat.stat.plan(cfg)
%
% Finds the maps (cfg.maps selector in cfg.input_dir, or the 'path' column
% of cfg.design_tsv for the custom design), joins them with participants.tsv
% and drops subjects that lack a map, a level (within designs) or a value
% in a used column; they are listed in unit.dropped. output_dir defaults to
% input_dir; outputs go to <output_dir>/group/<name>/. unit.image_files{k}
% lists, per map, the image of image covariate k (found here, so that the
% files are part of the unit: editing one makes seecat.run redo the unit).

if isempty(cfg.name)
    error('SeeCAT:stat', 'Set "name" (letters and digits): the analysis folder group/<name>/.');
end
if strcmp(cfg.design,'gamlss')
    if ~isempty(cfg.factor) || ~isempty(cfg.levels) || ~isempty(cfg.regressors) || ...
            ~isempty(cfg.covariates) || ~isempty(cfg.image_covariates) || ~isempty(cfg.design_tsv) || ...
            ~isempty(cfg.contrasts) || ~strcmp(cfg.variance,'auto')
        error('SeeCAT:stat','For GAMLSS, specify predictors separately under location, scale and shape. Clear GLM design options.');
    end
    if ~isempty(cfg.inference) && ~isequal(cfg.inference,{'cluster_fwe'})
        error('SeeCAT:stat','GAMLSS produces fit maps. Clear GLM inference options.');
    end
    cfg.inference = {};
end
within = any(strcmp(cfg.design, {'paired', 'anova1_rm'}));
if strcmp(cfg.design, 'custom')
    [maps, dropped] = customMaps(cfg);
    root = fileparts(cfg.design_tsv);
else
    L = seecat.bids.layout(cfg.input_dir);
    root = L.root;
    [maps, dropped] = bidsMaps(cfg, L, within);
end
if isempty(cfg.output_dir)
    cfg.output_dir = root;
end
if isempty(cfg.work_dir)
    cfg.work_dir = fullfile(fileparts(cfg.output_dir), 'seecat_work');
end
if height(maps) < 3
    error('SeeCAT:stat', 'Only %d map(s) left for the analysis.', height(maps));
end
files = cell(numel(cfg.image_covariates), 1);
for k = 1:numel(cfg.image_covariates)
    files{k} = imageFiles(cfg.image_covariates{k}, maps, cfg);
end
units = struct('id', cfg.name, 'maps', maps, 'dropped', {dropped}, 'image_files', {files});
end

function files = imageFiles(sel, maps, cfg)
% The image of an image covariate (a map selector) for every map's subject
L = seecat.bids.layout(cfg.input_dir);
files = cell(height(maps), 1);
for i = 1:height(maps)
    args = {'ext', {'.nii', '.nii.gz'}, 'sub', maps.sub{i}};
    for f = fieldnames(sel)'
        args = [args, f, {sel.(f{1})}]; %#ok<AGROW>
    end
    F = seecat.bids.query(L, args{:});
    if numel(F) ~= 1
        error('SeeCAT:stat', 'Image covariate: %d matches for sub-%s (need exactly 1).', numel(F), maps.sub{i});
    end
    files{i} = F.path;
end
end

function [maps, dropped] = bidsMaps(cfg, L, within)
args = {'ext', {'.nii', '.nii.gz'}, 'sub', cfg.subjects};
sel = seecat.bids.map_selector(cfg);              % cfg.maps + sessions, task, runs
for f = fieldnames(sel)'
    args = [args, f, {sel.(f{1})}]; %#ok<AGROW>
end
if within
    if isempty(cfg.factor)
        error('SeeCAT:stat', 'The %s design needs "factor": the entity that holds the level (e.g. ses, desc).', cfg.design);
    end
    args = [args, {cfg.factor, cfg.levels}];
end
F = seecat.bids.query(L, args{:});
if isempty(F)
    error('SeeCAT:stat', 'No maps in %s match the selector.', L.root);
end
[F, qcDropped] = dropExcluded(F, cfg, L.root);
sub = arrayfun(@(f) f.ent.sub, F, 'UniformOutput', false);
level = repmat({''}, numel(F), 1);
if within
    level = arrayfun(@(f) ent(f, cfg.factor), F, 'UniformOutput', false);
end
key = strcat(sub, '|', level);
[u, ~, k] = unique(key);
dup = u(accumarray(k, 1) > 1);
if ~isempty(dup)
    error('SeeCAT:stat', 'Several maps match for %s; narrow the selector (e.g. space, task, run).', ...
        strjoin(strrep(dup, '|', ' '), ', '));
end
maps = table({F.path}', sub, level, 'VariableNames', {'path', 'sub', 'level'});
[maps, dropped] = joinParticipants(maps, cfg, L.root);
dropped = [qcDropped, dropped];
if within
    lv = cfg.levels;
    if isempty(lv)
        lv = unique(maps.level, 'stable');
    end
    complete = splitapply(@(x) all(ismember(lv, x)), maps.level, findgroups(maps.sub));
    subs = unique(maps.sub, 'stable');
    [~, order] = sort(subs);
    subs = subs(order);
    lack = subs(~complete(:));
    for s = lack'
        dropped{end+1} = sprintf('sub-%s: not every level of %s', s{1}, cfg.factor); %#ok<AGROW>
    end
    maps = maps(~ismember(maps.sub, lack), :);
    [~, o] = sortrows([findgroups(maps.sub), cellfun(@(x) find(strcmp(lv, x)), maps.level)]);
    maps = maps(o, :);
end
end

function [maps, dropped] = joinParticipants(maps, cfg, root)
used = [{cfg.factor}, cfg.regressors(:)', cfg.covariates(:)'];
if any(strcmp(cfg.design, {'paired', 'anova1_rm'}))
    used = setdiff(used, {cfg.factor});
end
if strcmp(cfg.design,'gamlss')
    [~,used] = seecat.stat.gamlss_design(cfg);
end
used = used(~cellfun(@isempty, used));
dropped = {};
f = cfg.participants;
if isempty(f)
    f = seecat.bids.participants_file(root);
end
if isempty(f)
    if ~isempty(used)
        error('SeeCAT:stat', 'participants.tsv not found; set "participants".');
    end
    return
end
factors = {cfg.factor};
codes = {};
if strcmp(cfg.design,'gamlss')
    factors = cfg.gamlss_factors;
    codes = cfg.gamlss_missing;
end
P = seecat.bids.add_volumes(seecat.bids.read_participants(f,factors,codes), root);   % + gm_ml ... tiv_ml (prep)
id = strcat('sub-', maps.sub);
[in, row] = ismember(id, P.participant_id);
for s = unique(id(~in))'
    dropped{end+1} = sprintf('%s: not in participants.tsv', s{1}); %#ok<AGROW>
end
maps = maps(in, :);
row = row(in);
for c = used
    if ~ismember(c{1}, P.Properties.VariableNames)
        error('SeeCAT:stat', 'Column "%s" is not in %s.', c{1}, f);
    end
    maps.(c{1}) = P.(c{1})(row);
end
ok = true(height(maps), 1);
for c = used
    v = maps.(c{1});
    if isnumeric(v)
        bad = ~isfinite(v);
    else
        bad = cellfun(@(x) isempty(x) || strcmp(x, 'n/a'), cellstr(string(v)));
    end
    for s = unique(maps.sub(bad))'
        dropped{end+1} = sprintf('sub-%s: no value for %s', s{1}, c{1}); %#ok<AGROW>
    end
    ok = ok & ~bad;
end
if any(strcmp(cfg.design, {'two_sample', 'anova1'})) && ~isempty(cfg.levels)
    inLevels = ismember(cellstr(string(maps.(cfg.factor))), cfg.levels);
    ok = ok & inLevels;
end
maps = maps(ok, :);
end

function [maps, dropped] = customMaps(cfg)
if isempty(cfg.design_tsv)
    error('SeeCAT:stat', 'The custom design needs "design_tsv" with a path column.');
end
T = seecat.io.read_tsv(cfg.design_tsv);
if ~ismember('path', T.Properties.VariableNames)
    error('SeeCAT:stat', '%s has no "path" column.', cfg.design_tsv);
end
d = fileparts(cfg.design_tsv);
p = cellstr(string(T.path));
if ~isempty(cfg.tfce.block_column)
    block = cfg.tfce.block_column;
    if ~strcmp(cfg.tfce.scheme,'within') || ~ismember(block,T.Properties.VariableNames) || ismember(block,{'path','sub','level'})
        error('SeeCAT:stat','Specify a valid block column and the within scheme.');
    end
    opts = detectImportOptions(cfg.design_tsv,'FileType','text','Delimiter','\t','VariableNamingRule','preserve');
    opts = setvartype(opts,block,'char');
    opts.DataLines = [2 Inf];
    raw = readtable(cfg.design_tsv,opts);
    T.(block) = raw.(block);
    if any(ismember(T.(block),{'','n/a'})), error('SeeCAT:stat','Missing block assignment.'); end
elseif strcmp(cfg.tfce.scheme,'within')
    error('SeeCAT:stat','Custom within-block TFCE requires tfce.block_column.');
end
rel = ~cellfun(@(x) ~isempty(regexp(x, '^([a-zA-Z]:|/|\\)', 'once')), p);
p(rel) = fullfile(d, p(rel));
T.path = p;
T.sub = cellfun(@(x) regexprep(char(regexp(x, 'sub-[a-zA-Z0-9]+', 'match', 'once')), '^sub-', ''), p, 'UniformOutput', false);
T.level = repmat({''}, height(T), 1);
dropped = {};
root = cfg.input_dir;
if isempty(root), root=d; end
excluded = {};
if cfg.qc_exclusions, excluded = seecat.qc.exclusions(root); end
num = varfun(@isnumeric,T,'OutputFormat','uniform');
ok = all(isfinite(T{:,num}),2);
keys = cell(height(T),1);
for i = 1:height(T)
    [~,keys{i}] = seecat.util.canonical_path(p{i});
    reason = '';
    if ~isfile(p{i})
        reason = 'missing image';
    elseif ~ok(i)
        reason = 'missing design value';
    elseif ismember(seecat.qc.exclusions('key',p{i}),excluded)
        reason = 'excluded by QC';
    end
    if ~isempty(reason)
        ok(i) = false;
        dropped{end+1} = sprintf('row %d (%s): %s',i,p{i},reason); %#ok<AGROW>
    end
end
if numel(unique(keys(ok)))~=nnz(ok), error('SeeCAT:stat','Repeated image path in custom design.'); end
maps = T(ok,:);
end

function v = ent(f, key)
v = '';
if isfield(f.ent, key)
    v = f.ent.(key);
end
end

function [F, dropped] = dropExcluded(F, cfg, root)
% Maps of runs (or T1w images) excluded by QC (reports/qc_exclusions.tsv)
dropped = {};
if ~isfield(cfg, 'qc_exclusions') || ~cfg.qc_exclusions
    return
end
ex = seecat.qc.exclusions(root);
if isempty(ex)
    return
end
k = arrayfun(@(f) seecat.qc.exclusions('key', f.name), F, 'UniformOutput', false);
out = ismember(k, ex);
dropped = strcat(unique(k(out))', {': excluded by QC'});
F = F(~out);
if isempty(F)
    error('SeeCAT:stat', 'Every matching map is excluded by QC (reports/qc_exclusions.tsv).');
end
end

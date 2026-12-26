function [paths,marker,stamp] = corrected_paths(unit,cfg)
% Match a completed run and its published images to this exact design.
logs = fullfile(cfg.output_dir,'logs');
key = ['harmonize_' unit.id];
marker = fullfile(logs,'done',[key '.json']);
manifest = fullfile(logs,'outputs',[key '.txt']);
if ~isfile(marker) || ~isfile(manifest) || isfolder(fullfile(logs,'locks',key))
    error('SeeCAT:analyze','Run Harmonize with this selection and wait for it to finish before comparing.');
end
stamp = fileread(marker);
done = jsondecode(stamp);
if ~isfield(done,'output_hash')
    error('SeeCAT:analyze','This older run lacks output fingerprints. Rerun Harmonize to compare.');
end
try
    actual = seecat.util.output_digest(manifest,cfg.output_dir);
catch
    error('SeeCAT:analyze','Cannot verify corrected maps. Rerun Harmonize to compare.');
end
if ~strcmp(done.output_hash,actual)
    error('SeeCAT:analyze','Corrected content changed. Run Harmonize again.');
end
options = seecat.util.plan_fields(cfg);
options = rmfield(options,{'n_workers','overwrite','keep_work'});
% A marker can predate the DeRed fields independently of the other
% model-specific options. Compare each schema against the original settings.
same = matchesOptions(done.config_hash,options);
if ~same && ~ismember(cfg.method,{'ica_dp2','heron'})
    keys = fieldnames(options);
    legacyKeys = keys(startsWith(keys,'ica_dp2_') | startsWith(keys,'heron_'));
    same = matchesOptions(done.config_hash,rmfield(options,legacyKeys));
end
if ~same || ~strcmp(done.input_hash,seecat.util.input_fingerprint(unit,cfg))
    error('SeeCAT:analyze','The model settings, selected inputs or participant values changed. Run Harmonize again.');
end
published = splitlines(string(fileread(manifest)));
sources = unit.maps.path;
paths = cell(size(sources));
legacy = strings(0,1);
for i = 1:numel(paths)
    rel = seecat.harmonize.output_name(sources{i},cfg.label);
    paths{i} = fullfile(cfg.output_dir,rel);
    side = regexprep(rel,'\.nii(\.gz)?$','.json');
    json = fullfile(cfg.output_dir,side);
    if ~all(ismember([string(rel);string(side)],published)) || ~isfile(paths{i}) || ~isfile(json)
        error('SeeCAT:analyze','Missing published map or sidecar for %s. Run Harmonize again.',sources{i});
    end
    meta = jsondecode(fileread(json));
    if ~strcmp(meta.Harmonization,cfg.method) || ~isequal(string(meta.Sources),string(strrep(sources{i},'\','/'))) || ...
            ~strcmp(string(meta.Site),string(unit.maps.(cfg.site)(i))) || ...
            (isfield(meta,'HarmonizeUnit') && ~strcmp(meta.HarmonizeUnit,unit.id))
        error('SeeCAT:analyze','Corrected image provenance does not match the selected source and run: %s',paths{i});
    end
    if ~isfield(meta,'HarmonizeUnit'), legacy(end+1,1) = string(rel); end %#ok<AGROW>
end
% Older sidecars identify sources but not their unit. Reject ambiguous ownership.
if ~isempty(legacy)
    others = dir(fullfile(logs,'outputs','harmonize_*.txt'));
    for j = 1:numel(others)
        if strcmp(others(j).name,[key '.txt']), continue, end
        if any(ismember(legacy,splitlines(string(fileread(fullfile(others(j).folder,others(j).name))))))
            error('SeeCAT:analyze','Multiple runs used the same output names. Rerun Harmonize with a distinct output label.');
        end
    end
end
end

function same = matchesOptions(expected,options)
same = strcmp(expected,seecat.util.hash(options));
if same || strcmp(options.method,'dered'), return, end
% Neither optional DeRed setting contributes to a NIfTI map fit.
options = rmfield(options,'dered_store_id_hashes');
same = strcmp(expected,seecat.util.hash(options));
if ~same && isempty(options.dered_validation_dir)
    same = strcmp(expected,seecat.util.hash(rmfield(options,'dered_validation_dir')));
end
end

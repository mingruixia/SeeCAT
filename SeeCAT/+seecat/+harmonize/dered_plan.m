function [u,cfg] = dered_plan(cfg)
% Plan a source-to-reference site pair for one anatomical orientation.
if ~isempty(fieldnames(cfg.maps)) || ~isempty(cfg.covariates) || ~isempty(cfg.nonlinear) || ...
        ~isempty(cfg.subjects) || ~isempty(cfg.sessions) || ~isempty(cfg.runs) || ~isempty(cfg.task) || ...
        ~strcmp(cfg.site,'site') || ~isempty(cfg.participants) || ~isempty(cfg.ref_site) || ~strcmp(cfg.mask,'gm') || ~isempty(cfg.ica_loadings)
    error('SeeCAT:harmonize','DeRed takes structural PNG slices organized by site. Clear map selectors, masks, participant filters and covariates.');
end
if ~isfile(cfg.dered_python)
    error('SeeCAT:harmonize','Select the Python executable for DeRed.');
end
orientation = cfg.dered_orientation;
input = seecat.util.canonical_path(cfg.input_dir);
if isempty(cfg.output_dir), cfg.output_dir = fullfile(input,'dered_results'); end
if isempty(cfg.work_dir), cfg.work_dir = fullfile(fileparts(cfg.output_dir),'seecat_work'); end
u.id = ['harmonize' cfg.label '_' orientation];
runner = fullfile(fileparts(mfilename('fullpath')),'dered');
u.worker = fullfile(runner,'predict.py');
u.model = fullfile(runner,'model.py');
cfg.dered_python = seecat.util.canonical_path(cfg.dered_python);
training = strcmp(cfg.dered_mode,'train');
legacy = ~training && isempty(cfg.dered_bundle) && ~isempty(cfg.dered_weights);
source = char(cfg.dered_source);
target = char(cfg.dered_target);
if legacy && isempty(source) && isempty(target)
    source = 'HUH'; target = 'ATV';
end
if isempty(regexp(source,'^[A-Za-z0-9][A-Za-z0-9_-]*$','once')) || ...
        isempty(regexp(target,'^[A-Za-z0-9][A-Za-z0-9_-]*$','once')) || strcmpi(source,target)
    error('SeeCAT:harmonize','Specify two distinct site folder names (letters, digits, underscore or hyphen).');
end
u.source_site = source;
u.target_site = target;
if ~legacy
    u.paired_worker = fullfile(runner,'paired.py');
    u.weights = {};
    u.target = {};
    u.bundle = '';
    u.mode = 'bundle';
    if training, u.mode = 'train'; end
    key = seecat.util.hash({source,target});
    u.id = sprintf('%s_%s_to_%s_%s_%s',u.id,source,target,key(1:8),u.mode);
    [u.source,u.positions,sourceKeys] = sliceList(fullfile(input,source,orientation));
    if ~isempty(cfg.dered_validation_dir)
        [u.validation_target,~,targetKeys] = sliceList(fullfile(cfg.dered_validation_dir,target,orientation));
        if ~isequal(sourceKeys,targetKeys) || ~isempty(intersect(u.source,u.validation_target))
            error('SeeCAT:harmonize','Validation needs distinct target scans for exactly the application participant IDs and slice positions.');
        end
    end
    if training
        if ~isfolder(cfg.dered_training_dir)
            error('SeeCAT:harmonize','Select the paired training image root.');
        end
        [u.train_source,u.train_positions,sk] = sliceList(fullfile(cfg.dered_training_dir,source,orientation));
        [u.train_target,tp,tk] = sliceList(fullfile(cfg.dered_training_dir,target,orientation));
        if ~isequal(sk,tk) || ~isequal(u.train_positions,tp)
            error('SeeCAT:harmonize','Training inputs must have the same pair IDs at each slice position at both sites.');
        end
        if isfield(u,'validation_target')
            ids = @(keys) lower(regexprep(string(keys),'^.*/',''));
            if ~isempty(intersect(ids(sk),ids(sourceKeys)))
                error('SeeCAT:harmonize','Paired evaluation needs participant IDs absent from training at every slice position.');
            end
        end
        groups = unique(tp);
        for j = 1:numel(groups)
            if nnz(strcmp(tp,groups{j})) < 2
                error('SeeCAT:harmonize','At least two distinct matched pairs are needed at position %s.',groups{j});
            end
        end
        if ~all(ismember(u.positions,groups)) || ~isempty(intersect(u.source,[u.train_source,u.train_target]))
            error('SeeCAT:harmonize','Use separate application images at positions represented in training.');
        end
    elseif isfile(cfg.dered_bundle)
        u.bundle = seecat.util.canonical_path(cfg.dered_bundle);
    else
        error('SeeCAT:harmonize','Select a saved DeRed model or switch to paired training.');
    end
    return
end
if ~isempty(cfg.dered_validation_dir)
    error('SeeCAT:harmonize','Paired validation requires a trained SeeCAT model. Legacy public weights use a separate reference cohort.');
end
if ~strcmp(source,'HUH') || ~strcmp(target,'ATV')
    error('SeeCAT:harmonize','The public weights are specific to HUH to ATV. Choose a saved model for your sites.');
end
u.mode = 'legacy';
u.source = pngList(fullfile(input,'HUH',orientation));
u.target = pngList(fullfile(input,'ATV',orientation));
names = {'ATV_site_factor_encoder','HUH_brain_factor_encoder','ATV_decoder'};
for i = 1:numel(names)
    u.weights{i} = seecat.util.canonical_path(fullfile(cfg.dered_weights,orientation,[names{i} '.hdf5']));
    if ~isfile(u.weights{i})
        error('SeeCAT:harmonize','Missing %s. Select an orientation with complete pretrained weights.',u.weights{i});
    end
end
u.positions = repmat({'.'},size(u.source));
end

function [files,positions,keys] = sliceList(folder)
% Flat images share one known slice position. Otherwise use one folder per position.
entries = dir(fullfile(folder,'*.png'));
entries = entries(~[entries.isdir]);
groups = dir(folder);
groups = groups([groups.isdir] & ~startsWith({groups.name},'.'));
positions = repmat({'.'},1,numel(entries));
for k = 1:numel(groups)
    part = dir(fullfile(folder,groups(k).name,'*.png'));
    part = part(~[part.isdir]);
    if isempty(part), continue, end
    if any(strcmp(positions,'.'))
        error('SeeCAT:harmonize','Use either flat PNGs or named slice-position folders in %s.',folder);
    end
    entries = [entries(:); part(:)];
    positions = [positions,repmat({groups(k).name},1,numel(part))];
end
if isempty(entries), error('SeeCAT:harmonize','No application or paired PNGs found in %s.',folder); end
keys = strcat(positions,'/',{entries.name});
[keys,ix] = sort(keys);
positions = positions(ix);
paths = fullfile({entries.folder},{entries.name});
files = cellfun(@seecat.util.canonical_path,paths(ix),'UniformOutput',false);
end

function files = pngList(d)
f = dir(fullfile(d,'*.png'));
f = f(~[f.isdir]);
if isempty(f), error('SeeCAT:harmonize','No PNG slices in %s.',d); end
files = sort(fullfile({f.folder},{f.name}));
end

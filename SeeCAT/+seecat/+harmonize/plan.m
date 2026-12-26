function [units, cfg] = plan(cfg)
% PLAN  One unit: every selected map, with its site and covariates.
%   [units, cfg] = seecat.harmonize.plan(cfg)
% output_dir defaults to input_dir, so the harmonised maps sit next to the
% originals; the report goes to <output_dir>/group/<unit>/, the unit being
% harmonize<label>_<maps>_<hash>, e.g. harmonizeComBat_PCCz_1a2b3c4d for maps
% desc PCC, stat z (see unitId below).
if strcmp(cfg.method,'heron')
    [units,cfg] = seecat.harmonize.heron_plan(cfg);
    return
end
if strcmp(cfg.method,'dered')
    if strcmp(cfg.label,'ComBat'), cfg.label = 'DeRed'; end
    [units,cfg] = seecat.harmonize.dered_plan(cfg);
    return
end
if isempty(fieldnames(cfg.maps))
    error('SeeCAT:harmonize','Select the maps to harmonise.');
end
if ismember(cfg.method,{'ica_dp','ica_dp2'})
    if isempty(cfg.ica_loadings) || ~isempty(cfg.ref_site)
        error('SeeCAT:harmonize','ICA-DP requires ICA loading columns and a blank reference site.');
    end
    if strcmp(cfg.method,'ica_dp2')
        m = numel(cfg.ica_loadings);
        if ~isempty(cfg.ica_dp2_screen) && (isempty(cfg.ica_dp2_ires) || numel(cfg.ica_dp2_screen) ~= m)
            error('SeeCAT:harmonize','Separate screening columns require scheme 2 and must match the projection column count.');
        end
        if ~isempty(cfg.ica_dp2_ires) && (numel(cfg.ica_dp2_ires) ~= m || m < 3)
            error('SeeCAT:harmonize','Scheme 2 requires at least three components and one IRes score per loading column.');
        end
        if strcmp(cfg.label,'ComBat')
            cfg.label = 'ICADP2';
            if ~isempty(cfg.ica_dp2_ires), cfg.label = 'ICADP2S2'; end
        end
    elseif strcmp(cfg.label,'ComBat')
        cfg.label = 'ICADP';
    end
end
if strcmp(cfg.method, 'combat_gam') && isempty(cfg.nonlinear)
    error('SeeCAT:harmonize', 'combat_gam needs "nonlinear" (e.g. age): the covariates fitted as splines.');
end
cols = unique([{cfg.site}, cfg.covariates(:)', cfg.nonlinear(:)'], 'stable');
if ismember(cfg.method,{'ica_dp','ica_dp2'}), cols = union(cols,cfg.ica_loadings,'stable'); end
if strcmp(cfg.method,'ica_dp2'), cols = union(cols,cfg.ica_dp2_screen,'stable'); end
[maps, dropped, root] = seecat.bids.select_maps(cfg.input_dir, seecat.bids.map_selector(cfg), cfg.subjects, cfg.participants, cols, ...
    cfg.qc_exclusions,{cfg.site});
if numel(unique(maps.sub))~=height(maps)
    error('SeeCAT:harmonize','Select one map per subject. Repeated observations are not independent.');
end
if ismember(cfg.method,{'ica_dp','ica_dp2'})
    if strcmp(cfg.method,'ica_dp2') && ~isempty(cfg.ica_dp2_screen) && ...
            ~all(varfun(@isnumeric,maps(:,cfg.ica_dp2_screen),'OutputFormat','uniform'))
        error('SeeCAT:harmonize','ICA-DP2 screening columns must be numeric.');
    end
    if numel(unique(maps.sub)) ~= height(maps) || ~all(varfun(@isnumeric,maps(:,cfg.ica_loadings),'OutputFormat','uniform'))
        error('SeeCAT:harmonize','ICA-DP needs one selected map per subject and numeric ICA loading columns.');
    end
end
if isempty(cfg.output_dir)
    cfg.output_dir = root;
end
if isempty(cfg.work_dir)
    cfg.work_dir = fullfile(fileparts(cfg.output_dir), 'seecat_work');
end
if height(maps) < 4
    error('SeeCAT:harmonize', 'Only %d map(s) left.', height(maps));
end
for c = cfg.nonlinear(:)'
    if ~isnumeric(maps.(c{1}))
        error('SeeCAT:harmonize', 'Nonlinear covariate %s is not numeric.', c{1});
    end
end
units = struct('id', unitId(cfg), 'maps', maps, 'dropped', {dropped});
end

function id = unitId(cfg)
% One unit per label and map selection, so harmonising several measures
% never makes one run replace another's outputs: a readable part (the
% selector values, at most 24 characters) and 8 hex characters of a hash of
% the whole selection (field names and values; their order does not
% matter), which tells apart selections that read the same once shortened.
sel = seecat.bids.map_selector(cfg);
names = sort(fieldnames(sel))';
vals = cellfun(@(f) strjoin(sort(cellstr(string(sel.(f)))), ','), names, 'UniformOutput', false);
tag = regexprep(strjoin(vals, ''), '[^a-zA-Z0-9]', '');
key = strjoin(strcat(names, '=', vals), ';');
h = seecat.util.hash(key);
id = ['harmonize' cfg.label '_' tag(1:min(end, 24)) '_' h(1:8)];
end

function check_targets(unit,cfg)
% Called under the shared publication lock, before skip or replacement.
targets = cellfun(@(f) seecat.harmonize.output_name(f,cfg.label),unit.maps.path,'UniformOutput',false);
targets = replace(string(targets(:)),'\','/');
targets = [targets;regexprep(targets,'\.nii(\.gz)?$','.json')];
if numel(unique(lower(targets)))~=numel(targets)
    error('SeeCAT:output','Selected maps have overlapping output names.');
end
read = @(f) replace(strip(splitlines(string(fileread(f)))),'\','/');
own = strings(0,1);
if isfile(unit.manifest), own=read(unit.manifest); end
check = unique([targets;own(own~="")]);
others = dir(fullfile(fileparts(unit.manifest),'harmonize_*.txt'));
[~,ownKey] = seecat.util.canonical_path(unit.manifest);
for i = 1:numel(others)
    f = fullfile(others(i).folder,others(i).name);
    [~,otherKey] = seecat.util.canonical_path(f);
    if strcmp(otherKey,ownKey), continue, end
    if any(ismember(lower(check),lower(read(f))))
        error('SeeCAT:output','Another harmonization owns these outputs. Choose a distinct label or output folder.');
    end
end
for i = 1:numel(check)
    f = fullfile(cfg.output_dir,char(check(i)));
    if ~isfile(f), continue, end
    if ~ismember(check(i),own)
        error('SeeCAT:output','Unowned file %s. Choose another label.',f);
    end
    if endsWith(f,'.json') && ~startsWith(check(i),'group/')
        meta = jsondecode(fileread(f));
        if isfield(meta,'HarmonizeUnit') && ~strcmp(meta.HarmonizeUnit,unit.id)
            error('SeeCAT:output','Conflicting harmonization provenance in %s.',f);
        end
    end
end
end

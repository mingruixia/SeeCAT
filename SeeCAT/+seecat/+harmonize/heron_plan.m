function [u,cfg] = heron_plan(cfg)
% Plan a HERON run from the author's application and reference slice lists.
if ~isempty(fieldnames(cfg.maps)) || ~isempty(cfg.participants) || ~strcmp(cfg.site,'site') || ...
        ~isempty(cfg.subjects) || ~isempty(cfg.runs) || ~isempty(cfg.task) || ~isempty(cfg.sessions) || ...
        ~isempty(cfg.covariates) || ~isempty(cfg.nonlinear) || ~isempty(cfg.ref_site) || ~strcmp(cfg.mask,'gm')
    error('SeeCAT:harmonize','HERON uses its own curated slice lists. Clear NIfTI map selectors, participant filters, masks and covariates.');
end
input = seecat.util.canonical_path(cfg.input_dir);
if isempty(cfg.output_dir), cfg.output_dir = fullfile(input,'heron_results'); end
if isempty(cfg.work_dir), cfg.work_dir = fullfile(fileparts(cfg.output_dir),'seecat_work'); end
if strcmp(cfg.label,'ComBat'), cfg.label = 'HERON'; end
u.application = fullfile(input,'preprocessed_datalist.json');
u.reference = cfg.heron_reference_list;
u.checkpoint = cfg.heron_checkpoint;
u.runner = fullfile(fileparts(mfilename('fullpath')),'heron','predict.py');
u.entry = fullfile(cfg.heron_repo,'Infer.py');
for path = {cfg.heron_python,u.application,u.reference,u.checkpoint,u.entry}
    if isempty(path{1}) || ~isfile(path{1})
        error('SeeCAT:harmonize','Missing HERON input, interpreter or Infer.py: %s',path{1});
    end
end
cfg.heron_python = seecat.util.canonical_path(cfg.heron_python);
if isempty(strtrim(cfg.heron_site)) || isempty(strtrim(cfg.heron_subject))
    error('SeeCAT:harmonize','Choose the exact reference site and subject IDs from the reference list.');
end
for name = {'entry','reference','checkpoint'}
    u.(name{1}) = seecat.util.canonical_path(u.(name{1}));
end
repo = fileparts(u.entry);
u.code = {u.entry};
for folder = {'models','configs','dataloader'}
    code = dir(fullfile(repo,folder{1},'**','*.py'));
    u.code = [u.code, fullfile({code.folder},{code.name})]; %#ok<AGROW>
end
u.stacks = unique([stacks(u.application,'test'); stacks(u.reference,'train')]);
% Inference must notice replacements even when a large input keeps its timestamp.
u.content_files = [{u.application; u.reference; u.checkpoint}; u.stacks(:)];
key = seecat.util.hash({u.application,u.reference,cfg.heron_site,cfg.heron_subject});
u.id = ['harmonize' cfg.label '_' key(1:12)];

    function files = stacks(list,split)
        rows = jsondecode(fileread(list));
        if ~isstruct(rows) || ~all(isfield(rows,{'datasplit','img','subject','site'}))
            error('SeeCAT:harmonize','Invalid HERON slice list: %s',list);
        end
        pick = strcmp(string({rows.datasplit}),split);
        if strcmp(split,'train')
            pick = pick & strcmp(string({rows.site}),cfg.heron_site) & strcmp(string({rows.subject}),cfg.heron_subject);
        end
        if ~any(pick), error('SeeCAT:harmonize','No matching %s records in %s.',split,list); end
        files = unique({rows(pick).img})';
        for j = 1:numel(files)
            f = java.io.File(files{j});
            if ~f.isAbsolute(), f = java.io.File(fileparts(list),files{j}); end
            files{j} = char(f.getCanonicalPath());
            if ~isfile(files{j}), error('SeeCAT:harmonize','Missing HERON image stack: %s',files{j}); end
        end
    end
end

function result = dered_run(u,cfg,log)
% Run inference in the selected interpreter without shell interpolation.
stage = tempname(u.work_dir);
mkdir(stage);
job = fullfile(stage,'job.json');
task = struct('source',{u.source},'target',{u.target},'positions',{u.positions}, ...
    'source_site',u.source_site,'target_site',u.target_site,'mode',u.mode, ...
    'weights',{u.weights},'orientation',cfg.dered_orientation,'output',stage);
if strcmp(u.mode,'train')
    task.train_source = u.train_source;
    task.train_target = u.train_target;
    task.train_positions = u.train_positions;
    task.epochs = cfg.dered_epochs;
    log('Training DeRed %s to %s on %d paired slices for %d epochs.', ...
        u.source_site,u.target_site,numel(u.train_source),cfg.dered_epochs);
elseif strcmp(u.mode,'bundle')
    task.bundle = u.bundle;
end
seecat.util.write_json(job,task);
args = java.util.ArrayList();
for a = {cfg.dered_python,'-B',u.worker,job}
    args.add(java.lang.String(a{1}));
end
pb = java.lang.ProcessBuilder(args);
if ispc && ~strcmp(u.mode,'legacy') && isempty(getenv('TF_ENABLE_ONEDNN_OPTS'))
    % The portable CPU kernels avoid high temporary memory use during paired backpropagation.
    environment = pb.environment();
    environment.put('TF_ENABLE_ONEDNN_OPTS','0');
end
pb.redirectErrorStream(true);
trace = fullfile(stage,'python.log');
pb.redirectOutput(java.io.File(trace));
proc = pb.start();
status = proc.waitFor();
if status ~= 0
    msg = fileread(trace);
    lines = splitlines(strtrim(msg));
    error('SeeCAT:harmonize','DeRed Python failed (%d): %s\n%s',status,lines{end},msg(max(1,end-3000):end));
end
pub = struct('output_dir',cfg.output_dir,'work_dir',u.work_dir,'manifest',u.manifest);
for i = 1:numel(u.source)
    [~,name] = fileparts(u.source{i});
    file = ['harmonized_' name '.png'];
    if ~strcmp(u.positions{i},'.'), file = fullfile(u.positions{i},file); end
    seecat.util.publish_output(fullfile(stage,file),fullfile('group',u.id,file),[],pub);
end
report = struct('Harmonization','DeRed','SourceSite',u.source_site,'TargetSite',u.target_site,'Workflow',u.mode,...
    'Orientation',cfg.dered_orientation,'SourceImages',{u.source},'ReferenceImages',{u.target},...
    'Weights',{u.weights},'Software',['SeeCAT ' seecat.version()]);
if strcmp(u.mode,'train')
    file = 'dered-model.zip';
    report.Model = fullfile('group',u.id,file);
    report.TrainingPairs = numel(u.train_source);
    report.TrainingEpochs = cfg.dered_epochs;
    seecat.util.publish_output(fullfile(stage,file),report.Model,[],pub);
elseif strcmp(u.mode,'bundle')
    report.Model = u.bundle;
end
file = fullfile(stage,'report.json');
seecat.util.write_json(file,report);
seecat.util.publish_output(file,fullfile('group',u.id,'report.json'),[],pub);
result = struct('n_source',numel(u.source),'n_reference',numel(u.target));
log('DeRed: %d slices mapped from %s to %s.',result.n_source,u.source_site,u.target_site);
end

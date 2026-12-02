function result = dered_run(u,cfg,log)
% Run inference in the selected interpreter without shell interpolation.
stage = tempname(u.work_dir);
mkdir(stage);
job = fullfile(stage,'job.json');
task = struct('source',{u.source},'target',{u.target},'positions',{u.positions}, ...
    'source_site',u.source_site,'target_site',u.target_site,'mode',u.mode, ...
    'weights',{u.weights},'orientation',cfg.dered_orientation,'output',stage);
if isfield(u,'validation_target'), task.validation_target = u.validation_target; end
if strcmp(u.mode,'train')
    task.train_source = u.train_source;
    task.train_target = u.train_target;
    task.train_positions = u.train_positions;
    task.epochs = cfg.dered_epochs;
    task.store_training_id_hashes = logical(cfg.dered_store_id_hashes);
    if task.store_training_id_hashes
        log('The model ZIP will contain salted participant ID hashes. Predictable IDs can be identified; assess before sharing.');
    else
        log('The model ZIP will omit participant ID hashes. For later reuse, confirm cohort independence separately.');
    end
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
if isfield(u,'validation_target')
    qc = jsondecode(fileread(fullfile(stage,'paired-validation.json')));
    report.PairedValidation = qc;
    log('Paired validation: mean participant MAE %.3f before, %.3f after; %d of %d participants improved.', ...
        qc.mae_before,qc.mae_after,qc.n_improved,qc.n_participants);
    log('Saved output changed %.2f%% of shared foreground pixels on average; %d of %d participants were unchanged.', ...
        100*qc.foreground_change.mean_pixel_fraction,qc.foreground_change.n_unchanged_participants,qc.n_participants);
    channels = qc.channelwise;
    log('Paired validation (per-channel MAE): %.3f before, %.3f after; %d of %d participants improved.', ...
        channels.mae_before,channels.mae_after,channels.n_improved,qc.n_participants);
    if isfield(qc,'paired_offset_baseline')
        baseline = qc.paired_offset_baseline;
        log('Training-pair mean offset: RGB MAE %.3f; DeRed had lower error for %d of %d participants.', ...
            baseline.channelwise_mae,baseline.n_dered_better_than_baseline,qc.n_participants);
    end
    if ~qc.training_ids_checked
        log('Training IDs unavailable in this bundle; confirm independence from the training cohort separately.');
    end
end
file = fullfile(stage,'report.json');
seecat.util.write_json(file,report);
seecat.util.publish_output(file,fullfile('group',u.id,'report.json'),[],pub);
result = struct('n_source',numel(u.source),'n_reference',numel(u.target));
if isfield(u,'validation_target')
    result.validation_mae_before = qc.mae_before;
    result.validation_mae_after = qc.mae_after;
    result.validation_rgb_mae_before = channels.mae_before;
    result.validation_rgb_mae_after = channels.mae_after;
    if isfield(qc,'paired_offset_baseline')
        result.validation_rgb_mae_baseline = qc.paired_offset_baseline.channelwise_mae;
    end
end
log('DeRed: %d slices mapped from %s to %s.',result.n_source,u.source_site,u.target_site);
end

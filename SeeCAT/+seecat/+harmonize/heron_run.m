function result = heron_run(u,cfg,log)
stage = tempname(u.work_dir);
mkdir(stage);
try
    result = runStage(u,cfg,log,stage);
catch err
    failure = MException('SeeCAT:harmonize','HERON failed. Diagnostic folder: %s\n%s',stage,err.message);
    throwAsCaller(addCause(failure,err));
end
end

function result = runStage(u,cfg,log,stage)
job = struct('application',u.application,'reference',u.reference,'entry',u.entry, ...
    'checkpoint',u.checkpoint,'site',cfg.heron_site,'subject',cfg.heron_subject);
jobFile = fullfile(stage,'job.json');
seecat.util.write_json(jobFile,job);
args = java.util.ArrayList();
for a = {cfg.heron_python,'-B',u.runner,jobFile}
    args.add(java.lang.String(a{1}));
end
pb = java.lang.ProcessBuilder(args);
pb.redirectErrorStream(true);
trace = fullfile(stage,'python.log');
pb.redirectOutput(java.io.File(trace));
log('Running HERON with the selected reference site and subject.');
proc = pb.start();
if proc.waitFor() ~= 0
    msg = strtrim(fileread(trace));
    error('SeeCAT:harmonize','HERON inference failed: %s',msg(max(1,end-2999):end));
end
report = jsondecode(fileread(fullfile(stage,'report.json')));
pub = struct('output_dir',cfg.output_dir,'work_dir',u.work_dir,'manifest',u.manifest);
dest = fullfile('group',u.id);
for k = 1:numel(report.outputs)
    name = report.outputs(k).file;
    seecat.util.publish_output(fullfile(stage,'predictions',name),fullfile(dest,name),[],pub);
end
seecat.util.publish_output(fullfile(stage,'report.json'),fullfile(dest,'report.json'),[],pub);
result = struct('n_volumes',numel(report.outputs),'reference_site',cfg.heron_site);
end

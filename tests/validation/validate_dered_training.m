function validate_dered_training(pythonExe,root,storeHashes)
% Train on deterministic synthetic matched subjects and reload for independent images.
% Pass an empty scratch directory and a Python with dered/requirements.txt.
if nargin < 3, storeHashes = false; end
if isfolder(root)
    entries = dir(root);
    assert(all(ismember({entries.name},{'.','..'})),'Use an empty scratch directory.');
end
cfg = seecat.config('harmonize');
cfg.method = 'dered';
cfg.dered_mode = 'train';
cfg.dered_source = 'CenterA';
cfg.dered_target = 'CenterB';
cfg.dered_orientation = 'coronal';
cfg.dered_python = pythonExe;
cfg.dered_epochs = 1;
cfg.dered_store_id_hashes = storeHashes;
cfg.dered_training_dir = fullfile(root,'pairs');
cfg.input_dir = fullfile(root,'application');
cfg.dered_validation_dir = fullfile(root,'validation');
cfg.output_dir = fullfile(root,'results');
cfg.work_dir = fullfile(root,'work');
cfg.n_workers = 0;
positions = {'z050','z062'};
[x,y] = meshgrid(1:176);
for pos = 1:numel(positions)
    for subject = 1:4
        if subject == 4 && pos == 2, continue, end
        signal = uint8(30 + mod(x+2*y,60) + ...
            110 * ((x-70-3*subject).^2 + (y-90-pos).^2 < 1300));
        name = sprintf('pair%02d.png',subject);
        if subject < 3
            saveImage(cfg.dered_training_dir,cfg.dered_source,positions{pos},name,signal);
            saveImage(cfg.dered_training_dir,cfg.dered_target,positions{pos},name,uint8(0.8*double(signal)+15));
        else
            saveImage(cfg.dered_validation_dir,cfg.dered_target,positions{pos},name,uint8(0.8*double(signal)+15));
            saveImage(cfg.input_dir,cfg.dered_source,positions{pos},name,signal);
        end
    end
end
[train,~] = seecat.harmonize.plan(cfg);
result = seecat.run(cfg);
assert(strcmp(result.status{1},'ok'),result.message{1});
trained = fullfile(cfg.output_dir,'group',train.id);
cfg.dered_bundle = fullfile(trained,'dered-model.zip');
assert(isfile(cfg.dered_bundle));
metaDir = fullfile(root,'metadata');
unzip(cfg.dered_bundle,metaDir);
meta = jsondecode(fileread(fullfile(metaDir,'model.json')));
assert(isfield(meta,'training_id_hashes') == storeHashes && isfield(meta,'training_id_salt') == storeHashes);
assert(strcmp(meta.paired_offset_encoding,'sum') && isequal(meta.pair_counts(:),[2;2]));
training = jsondecode(fileread(fullfile(trained,'report.json')));
qc = training.PairedValidation;
assert(qc.n_participants == 2 && qc.n_slices == 3 && qc.training_ids_checked);
assert(all(isfinite([qc.mae_before qc.mae_after])));
cfg.dered_mode = 'reuse';
cfg.dered_training_dir = '';
[reuse,~] = seecat.harmonize.plan(cfg);
result = seecat.run(cfg);
assert(strcmp(result.status{1},'ok'),result.message{1});
report = jsondecode(fileread(fullfile(cfg.output_dir,'group',reuse.id,'report.json')));
expected = qc; expected.training_ids_checked = storeHashes;
assert(isequal(report.PairedValidation,expected));
% Subject 3 has two positions, subject 4 has one. Give each subject equal weight.
errors = zeros(2,2);
rgbErrors = zeros(2,3);
baselineErrors = zeros(2,1);
for i = 1:numel(train.source)
    [~,id] = fileparts(train.source{i});
    pos = train.positions{i};
    ref = double(imread(train.validation_target{i}));
    src = double(imread(train.source{i}));
    image = fullfile(pos,['harmonized_' id '.png']);
    first = imread(fullfile(trained,image));
    second = imread(fullfile(cfg.output_dir,'group',reuse.id,image));
    assert(isequal(first,second) && numel(unique(first)) > 1);
    pred = mean(double(first),3);
    mask = src > 15 & ref > 15;
    who = strcmp(id,'pair04') + 1;
    counts = [2 1];
    pairs = find(strcmp(train.train_positions,pos));
    offset = zeros(size(src));
    for k = pairs(:)'
        offset = offset + double(imread(train.train_target{k})) - double(imread(train.train_source{k}));
    end
    value = src + offset/numel(pairs);
    lo = floor(value);
    adjust = value-lo > 0.5 | (value-lo == 0.5 & mod(lo,2) ~= 0);
    baseline = min(255,max(0,lo + adjust));
    baselineErrors(who) = baselineErrors(who) + mean(abs(baseline(mask)-ref(mask))) / counts(who);
    for ch = 1:3
        plane = double(first(:,:,ch));
        rgbErrors(who,ch) = rgbErrors(who,ch) + mean(abs(plane(mask)-ref(mask))) / counts(who);
    end
    errors(who,:) = errors(who,:) + [mean(abs(src(mask)-ref(mask))), ...
        mean(abs(pred(mask)-ref(mask)))] / counts(who);
end
assert(max(abs(mean(errors,1)-[qc.mae_before qc.mae_after])) < 1e-8);
assert(nnz(errors(:,2)<errors(:,1)) == qc.n_improved);
rgb = qc.channelwise;
assert(isequal(string(rgb.order(:)),["R";"G";"B"]));
assert(max(abs(rgb.mae_before_by_channel(:)-qc.mae_before)) < 1e-8);
assert(max(abs(rgb.mae_after_by_channel(:)-mean(rgbErrors,1)')) < 1e-8);
assert(abs(rgb.mae_after-mean(rgbErrors(:))) < 1e-8);
assert(nnz(mean(rgbErrors,2)<errors(:,1)) == rgb.n_improved);
b = qc.paired_offset_baseline;
assert(abs(mean(baselineErrors)-b.channelwise_mae) < 1e-8);
assert(nnz(baselineErrors < errors(:,1)) == b.n_improved_over_input);
assert(nnz(mean(rgbErrors,2) < baselineErrors) == b.n_dered_better_than_baseline);
assert(abs(result.validation_rgb_mae_baseline-b.channelwise_mae) < 1e-8);
result = seecat.run(cfg);
assert(strcmp(result.status{1},'skipped'));
% Different paths can still carry a known training ID from another cohort.
overlap = cfg;
overlap.input_dir = fullfile(root,'overlap_source');
overlap.dered_validation_dir = fullfile(root,'overlap_target');
overlap.output_dir = fullfile(root,'overlap_result');
saveImage(overlap.input_dir,cfg.dered_source,positions{1},'pair01.png',uint8(src));
saveImage(overlap.dered_validation_dir,cfg.dered_target,positions{1},'pair01.png',uint8(ref));
result = seecat.run(overlap);
if storeHashes
    assert(strcmp(result.status{1},'failed') && contains(result.message{1},'overlap'));
else
    assert(strcmp(result.status{1},'ok'),result.message{1});
    report = jsondecode(fileread(fullfile(overlap.output_dir,'group',reuse.id,'report.json')));
    assert(~report.PairedValidation.training_ids_checked);
end
cfg.dered_validation_dir = '';
cfg.dered_target = 'WrongSite';
result = seecat.run(cfg);
assert(strcmp(result.status{1},'failed') && contains(result.message{1},'does not match'));
end

function saveImage(root,site,pos,name,image)
folder = fullfile(root,site,'coronal',pos);
if ~isfolder(folder), mkdir(folder); end
imwrite(image,fullfile(folder,name));
end

function validate_dered_training(pythonExe,root)
% Train on deterministic synthetic matched subjects and reload for independent images.
% Pass an empty scratch directory and a Python with dered/requirements.txt.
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
cfg.dered_training_dir = fullfile(root,'pairs');
cfg.input_dir = fullfile(root,'application');
cfg.output_dir = fullfile(root,'results');
cfg.work_dir = fullfile(root,'work');
cfg.n_workers = 0;
positions = {'z050','z062'};
[x,y] = meshgrid(1:176);
for pos = 1:numel(positions)
    for subject = 1:3
        signal = uint8(30 + mod(x+2*y,60) + ...
            110 * ((x-70-3*subject).^2 + (y-90-pos).^2 < 1300));
        name = sprintf('pair%02d.png',subject);
        if subject < 3
            saveImage(cfg.dered_training_dir,cfg.dered_source,positions{pos},name,signal);
            saveImage(cfg.dered_training_dir,cfg.dered_target,positions{pos},name,uint8(0.8*double(signal)+15));
        else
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
cfg.dered_mode = 'reuse';
cfg.dered_training_dir = '';
[reuse,~] = seecat.harmonize.plan(cfg);
result = seecat.run(cfg);
assert(strcmp(result.status{1},'ok'),result.message{1});
for p = positions
    image = fullfile(p{1},'harmonized_pair03.png');
    first = imread(fullfile(trained,image));
    second = imread(fullfile(cfg.output_dir,'group',reuse.id,image));
    assert(isequal(first,second) && numel(unique(first)) > 1);
end
result = seecat.run(cfg);
assert(strcmp(result.status{1},'skipped'));
cfg.dered_target = 'WrongSite';
result = seecat.run(cfg);
assert(strcmp(result.status{1},'failed') && contains(result.message{1},'does not match'));
end

function saveImage(root,site,pos,name,image)
folder = fullfile(root,site,'coronal',pos);
if ~isfolder(folder), mkdir(folder); end
imwrite(image,fullfile(folder,name));
end

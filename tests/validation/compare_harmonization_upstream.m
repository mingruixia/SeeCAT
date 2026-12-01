function compare_harmonization_upstream(icaRepo, deredRepo, pythonExe, out)
% Compare with the public examples using a new scratch output directory.
% Requires SPM, the upstream ICA-DP example, DeRed Data/Weights/Results and
% the DeRed Python environment. anova1 is used only as the reference test.
if isfolder(out), error('Choose a new output folder.'); end
root = fileparts(fileparts(fileparts(mfilename('fullpath'))));
addpath(fullfile(root,'SeeCAT'),icaRepo);
fixture = load(fullfile(icaRepo,'Var_Sim.mat'));
stream = RandStream('mt19937ar','Seed',4);
L = fixture.L;
Y = L*randn(stream,size(L,2),20);
protected = [fixture.Age(:),fixture.HC_ASD(:)];
p = arrayfun(@(k) anova1(L(:,k),fixture.Site,'off'),1:size(L,2));
selected = find(p < .05/numel(p));
[actual,info] = seecat.harmonize.icadp(Y,fixture.Site(:),L,protected);
assert(isequal(info.selected_components,selected));
expected = f_dp_harmon(Y,L,selected,protected);
assert(max(abs(actual-expected),[],'all') < 1e-8);
cfg = seecat.config('harmonize');
cfg.method = 'dered';
cfg.dered_python = pythonExe;
cfg.dered_weights = fullfile(deredRepo,'Weights','ATV - HUH');
cfg.input_dir = fullfile(deredRepo,'Data');
cfg.output_dir = out;
cfg.n_workers = 0;
for orientation = {'coronal','sagittal'}
    ori = orientation{1};
    cfg.dered_orientation = ori;
    result = seecat.run(cfg);
    assert(strcmp(result.status{1},'ok'),result.message{1});
    src = dir(fullfile(cfg.input_dir,'HUH',ori,'*.png'));
    refs = dir(fullfile(deredRepo,'Results','HUH_to_ATV',ori,'*.png'));
    assert(numel(src)==numel(refs) && ~isempty(src));
    matched = false(numel(refs),1);
    for k = 1:numel(src)
        actual = double(imread(fullfile(out,'group',['harmonizeDeRed_' ori],['harmonized_' src(k).name])));
        % Upstream names outputs after target subjects. Compare the image
        % set one-to-one, with a tolerance of one 8-bit intensity level.
        different = arrayfun(@(r) max(abs(actual-double(imread(fullfile(r.folder,r.name)))),[],'all'),refs);
        hit = find(different <= 1 & ~matched);
        assert(isscalar(hit),'No unique reference match for %s',src(k).name);
        matched(hit) = true;
    end
    assert(all(matched));
    result = seecat.run(cfg);
    assert(strcmp(result.status{1},'skipped'));
end
end

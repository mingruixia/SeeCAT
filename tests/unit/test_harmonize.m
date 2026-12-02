function tests = test_harmonize
% Tests for seecat.harmonize: ComBat against neuroCombat (fixtures made by
% tests/validation/make_combat_reference.py), CovBat, splines, the pipeline.
%   results = runtests('tests/unit/test_harmonize.m')
tests = functiontests(localfunctions);
end

function setupOnce(~)
here = fileparts(mfilename('fullpath'));
addpath(fullfile(here, '..', '..', 'SeeCAT'));
spmDir = getenv('SEECAT_SPM');
if isempty(spmDir)
    spmDir = 'D:/verysync/dropbox/SciTools/MatlabToolbox/spm';
end
addpath(spmDir);
end

function testCombatEqualsNeuroCombat(tc)
d = fullfile(fileparts(mfilename('fullpath')), '..', 'fixtures', 'combat');
Y = readmatrix(fullfile(d, 'Y.csv'));
C = readtable(fullfile(d, 'covars.csv'));
mod = [double(C.group == 1), C.age];
v = {'param', struct(), 1e-4
    'nonparam', struct('parametric', false), 1e-6
    'noeb', struct('eb', false), 1e-6
    'meanonly', struct('mean_only', true), 1e-6
    'ref', struct('ref', 'B'), 1e-6};
for i = 1:size(v, 1)
    H = seecat.harmonize.combat(Y, C.site, mod, v{i, 2});
    R = readmatrix(fullfile(d, ['H_' v{i, 1} '.csv']));
    tc.verifyEqual(H, R, 'AbsTol', v{i, 3}, v{i, 1});   % neuroCombat computes in float32
end
end

function testCombatRemovesSitesAndKeepsGroups(tc)
rng(2);
n = 90;
site = repelem({'A'; 'B'; 'C'}, 30);
g = repmat([0; 1], 45, 1);
s = repelem([0; 2; -1], 30);
sc = repelem([1; 2; 0.5], 30);
Y = randn(n, 200) .* sc + g * 1.0 + s;          % the ComBat model: shared group effect
for m = {'combat', 'covbat'}
    if strcmp(m{1}, 'covbat')
        H = seecat.harmonize.covbat(Y, site, g);
    else
        H = seecat.harmonize.combat(Y, site, g);
    end
    siteMeans = [mean(H(s == 0 & g == 0, :), 'all'), mean(H(s == 2 & g == 0, :), 'all'), mean(H(s == -1 & g == 0, :), 'all')];
    tc.verifyLessThan(range(siteMeans), 0.25, m{1});
    groupEffect = mean(H(g == 1, :), 'all') - mean(H(g == 0, :), 'all');
    tc.verifyEqual(groupEffect, 1, 'AbsTol', 0.2, m{1});
    sds = arrayfun(@(k) std(H(s == k, :), 0, 'all'), [0 2 -1]);
    tc.verifyLessThan(max(sds) / min(sds), 1.3, m{1});
end
tc.verifyError(@() seecat.harmonize.combat(Y, repmat({'A'}, n, 1)), 'SeeCAT:harmonize');
end

function testSplineBasis(tc)
x = linspace(10, 80, 200)';
B = seecat.harmonize.spline_basis(x, 6);
tc.verifyEqual(size(B, 2), 6);
% straight lines are in the span, and the fit is linear beyond the boundary knots
r = x - [ones(200, 1), B] * ([ones(200, 1), B] \ x);
tc.verifyLessThan(max(abs(r)), 1e-8);
y = sin(x / 10);
f = [ones(200, 1), B] * ([ones(200, 1), B] \ y);
tc.verifyLessThan(sqrt(mean((f - y) .^ 2)), 0.05);
end

function testPipeline(tc)
rng(4);
root = tempname;
c = onCleanup(@() rmdir(root, 's'));
in = fullfile(root, 'derivatives', 'seecat');
M = [-3 0 0 9; 0 3 0 -9; 0 0 3 -9; 0 0 0 1];
n = 24;
site = repelem({'S1'; 'S2'; 'S3'}, 8);
grp = repmat({'CTL'; 'PAT'}, 12, 1);
age = 20 + 40 * rand(n, 1);
shift = repelem([0; 1.5; -1], 8);
for i = 1:n
    sub = sprintf('%02d', i);
    d = fullfile(in, ['sub-' sub], 'func');
    mkdir(d);
    v = randn(6, 6, 6) + 5 + shift(i) + strcmp(grp{i}, 'PAT') * 0.8;
    seecat.io.write_nii(v, struct('dim', [6 6 6], 'mat', M), ...
        fullfile(d, ['sub-' sub '_task-rest_space-IXI549Space_res-3_desc-PCC_stat-z_connectivity.nii.gz']));
    seecat.io.write_nii(v + randn(6, 6, 6), struct('dim', [6 6 6], 'mat', M), ...
        fullfile(d, ['sub-' sub '_task-rest_space-IXI549Space_res-3_desc-B_stat-z_connectivity.nii.gz']));
end
P = table(strcat('sub-', arrayfun(@(i) sprintf('%02d', i), (1:n)', 'UniformOutput', false)), site, grp, age, ...
    'VariableNames', {'participant_id', 'site', 'group', 'age'});
P.IC1 = shift;
seecat.io.write_tsv(P, fullfile(in, 'participants.tsv'));
cfg = seecat.config('harmonize');
cfg.input_dir = in;
cfg.maps = struct('desc', 'PCC', 'stat', 'z');
cfg.covariates = {'group'};
cfg.nonlinear = {'age'};
cfg.method = 'combat_gam';
cfg.mask = 'brain';
S = quiet(@() seecat.run(cfg));
tc.verifyEqual(S.status, {'ok'}, S.message{1});
preview = seecat.harmonize.analyze(cfg);
tc.verifyEqual(preview.counts(1)/preview.n_tested,S.site_effect_before,'AbsTol',1e-12);
tc.verifyEqual(preview.fwe_method,'SPM voxel FWE');
tc.verifyEqual(preview.sites,{'S1';'S2';'S3'});
tc.verifyGreaterThan(S.site_effect_before, 0.9);
tc.verifyLessThan(S.site_effect_after, 0.1);
f = fullfile(in, 'sub-03', 'func', 'sub-03_task-rest_space-IXI549Space_res-3_desc-PCCComBat_stat-z_connectivity.nii.gz');
tc.verifyTrue(exist(f, 'file') == 2);
j = jsondecode(fileread(strrep(f, '.nii.gz', '.json')));
tc.verifyEqual(j.Harmonization, 'combat_gam');
tc.verifyEqual(j.Site, 'S1');
R = dir(fullfile(in, 'group', 'harmonizeComBat_PCCz_*', 'harmonizeComBat_PCCz_*_report.json'));
tc.verifyNumElements(R, 1);
% a second measure is its own unit: the first one's maps stay
cfg.maps = struct('desc', 'B', 'stat', 'z');
S2 = quiet(@() seecat.run(cfg));
tc.verifyEqual(S2.status, {'ok'});
tc.verifyTrue(exist(f, 'file') == 2);
tc.verifyTrue(exist(strrep(f, 'desc-PCCComBat', 'desc-BComBat'), 'file') == 2);
% the harmonised maps are what Statistics then selects
cfg2 = seecat.config('stat');
cfg2.name = 'h';
cfg2.input_dir = in;
cfg2.maps = struct('desc', 'PCCComBat', 'stat', 'z');
cfg2.design = 'two_sample';
cfg2.factor = 'group';
cfg2.mask = 'brain';
units = seecat.stat.plan(seecat.config(cfg2));
tc.verifyEqual(height(units.maps), n);
cfg.method = 'ica_dp';
cfg.maps = struct('desc','PCC','stat','z');
cfg.ica_loadings = {'IC1'};
cfg.ica_alpha = 0.1;
cfg.ica_correction = 'fdr_bh';
I = quiet(@() seecat.run(cfg));
tc.verifyEqual(I.status,{'ok'},I.message{1});
tc.verifyTrue(isfile(strrep(f,'PCCComBat','PCCICADP')));
r = dir(fullfile(in,'group','*ICADP*','*_report.json'));
tc.assertNumElements(r,1);
report = jsondecode(fileread(fullfile(r.folder,r.name)));
tc.verifyEqual(report.ica_dp.alpha,0.1);
tc.verifyEqual(report.ica_dp.correction,'fdr_bh');

end

function out = quiet(fn)
[~, out] = evalc('fn()');
end

function testIcAdpProjection(tc)
site = repelem((1:3)',10);
age = repmat((1:10)',3,1);
L = [site, age, ones(30,1)];
Y = [site+age, age, site.^2];
[H,info] = seecat.harmonize.icadp(Y,site,L,age);
tc.verifyEqual(info.selected_components,1);
tc.verifyEqual(H(:,1),age+mean(site),'AbsTol',1e-12);
tc.verifyEqual(mean(H),mean(Y),'AbsTol',1e-12);
[H,info] = seecat.harmonize.icadp(Y,site,L,site);
tc.verifyEqual(info.removed_rank,0);
tc.verifyEqual(H,Y,'AbsTol',1e-12);
[H,info] = seecat.harmonize.icadp(Y,site,L(:,2:3),zeros(30,0));
tc.verifyEmpty(info.selected_components);
tc.verifyEqual(H,Y);
end

function testIcaMultipleComparisons(tc)
site = repelem([1;2],10);
noise = repmat((-4.5:4.5)',2,1);
target = [0.04 0.014 0.024 1];
% F(1,18) with known within-site variance and prescribed upper tails.
q = betaincinv(target,9,0.5);
F = 18*(1./q-1);
L = noise + (site-1.5).*sqrt(F*sum(noise.^2)/18/5);
Y = L;
keep = zeros(20,0);
[H,default] = seecat.harmonize.icadp(Y,site,L,keep);
tc.verifyEqual(default.p_values,target,'AbsTol',1e-12);
tc.verifyEmpty(default.selected_components);
tc.verifyEqual(H,Y);
[~,bh] = seecat.harmonize.icadp(Y,site,L,keep,0.05,'fdr_bh');
tc.verifyEqual(bh.selected_components,[2 3]);
[~,atCutoff] = seecat.harmonize.icadp(Y,site,L,keep,bh.adjusted_p_values(2),'fdr_bh');
tc.verifyEqual(atCutoff.selected_components,[2 3]);
tc.verifyEqual(bh.adjusted_p_values,[0.04*4/3 0.048 0.048 1],'AbsTol',1e-12);
[~,raw] = seecat.harmonize.icadp(Y,site,L,keep,0.05,'none');
tc.verifyEqual(raw.selected_components,1:3);
[~,strict] = seecat.harmonize.icadp(Y,site,L,keep,0.01,'none');
tc.verifyEmpty(strict.selected_components);
end

function testDeRedPlanAndFingerprint(tc)
root = tempname;
mkdir(root);
cleanup = onCleanup(@() rmdir(root,'s'));
cfg = seecat.config('harmonize');
cfg.method = 'dered';
cfg.input_dir = root;
cfg.dered_python = fullfile(root,'python.exe');
cfg.dered_weights = fullfile(root,'weights');
writeByte(cfg.dered_python,1);
for site = {'HUH','ATV'}
    folder = fullfile(root,site{1},'coronal');
    mkdir(folder);
    writeByte(fullfile(folder,'slice.png'),1);
end
writeByte(fullfile(root,'ATV','coronal','second.png'),1);
folder = fullfile(cfg.dered_weights,'coronal');
mkdir(folder);
for name = {'ATV_site_factor_encoder','ATV_decoder'}
    writeByte(fullfile(folder,[name{1} '.hdf5']),1);
end
tc.verifyError(@() seecat.harmonize.plan(cfg),'SeeCAT:harmonize');
weight = fullfile(folder,'HUH_brain_factor_encoder.hdf5');
writeByte(weight,1);
[u,planned] = seecat.harmonize.plan(cfg);
tc.verifyNumElements(u.source,1);
tc.verifyNumElements(u.target,2);
tc.verifyEqual(planned.label,'DeRed');
a = seecat.util.input_fingerprint(u,planned);
writeByte(weight,2);
tc.verifyNotEqual(a,seecat.util.input_fingerprint(u,planned));
cfg.covariates = {'age'};
tc.verifyError(@() seecat.harmonize.plan(cfg),'SeeCAT:harmonize');
end

function testDeRedRequiresMatchedTraining(tc)
root = tempname;
mkdir(root);
cleanup = onCleanup(@() rmdir(root,'s'));
cfg = seecat.config('harmonize');
cfg.method = 'dered';
cfg.dered_mode = 'train';
cfg.dered_source = 'SiteA';
cfg.dered_target = 'SiteB';
cfg.dered_python = fullfile(root,'python.exe');
writeByte(cfg.dered_python,1);
cfg.input_dir = fullfile(root,'apply');
cfg.dered_training_dir = fullfile(root,'train');
application = fullfile(cfg.input_dir,'SiteA','coronal','p01');
mkdir(application); writeByte(fullfile(application,'new.png'),1);
for s = {'SiteA','SiteB'}
    d = fullfile(cfg.dered_training_dir,s{1},'coronal','p01');
    mkdir(d); writeByte(fullfile(d,'one.png'),1);
end
tc.verifyError(@() seecat.harmonize.plan(cfg),'SeeCAT:harmonize');
writeByte(fullfile(d,'two.png'),1);
tc.verifyError(@() seecat.harmonize.plan(cfg),'SeeCAT:harmonize');
writeByte(fullfile(cfg.dered_training_dir,'SiteA','coronal','p01','two.png'),1);
u = seecat.harmonize.plan(cfg);
tc.verifyEqual(u.train_positions,{'p01','p01'});
tc.verifyNumElements(u.source,1);
cfg.dered_validation_dir = fullfile(root,'validation');
target = fullfile(cfg.dered_validation_dir,'SiteB','coronal','p01'); mkdir(target);
tc.verifyError(@() seecat.harmonize.plan(cfg),'SeeCAT:harmonize');
writeByte(fullfile(target,'new.png'),3);
paired = seecat.harmonize.plan(cfg);
tc.verifyNumElements(paired.validation_target,1);
first = seecat.util.input_fingerprint(paired,cfg);
writeByte(fullfile(target,'new.png'),4);
tc.verifyNotEqual(seecat.util.input_fingerprint(paired,cfg),first);
writeByte(fullfile(target,'one.png'),3); writeByte(fullfile(application,'one.png'),1);
tc.verifyError(@() seecat.harmonize.plan(cfg),'SeeCAT:harmonize');
cfg.dered_validation_dir = '';
cfg.input_dir = cfg.dered_training_dir;
tc.verifyError(@() seecat.harmonize.plan(cfg),'SeeCAT:harmonize');
end

function writeByte(path,value)
fid = fopen(path,'wb');
clean = onCleanup(@() fclose(fid));
fwrite(fid,value,'uint8');
end

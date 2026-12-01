function tests = test_site_analysis
tests = functiontests(localfunctions);
end

function setupOnce(tc)
root = fileparts(fileparts(fileparts(mfilename('fullpath'))));
addpath(fullfile(root,'SeeCAT'));
tc.TestData.root = tempname;
mkdir(tc.TestData.root);
cfg = seecat.config('harmonize');
cfg.input_dir = tc.TestData.root;
cfg.maps = struct('desc','metric');
cfg.mask = 'brain';
cfg.method = 'ica_dp'; % Preview does not need loadings or a fitted adjustment model.
sub = compose('sub-%02d',(1:6)');
site = repelem(["A";"B"],3);
P = table(sub,site,site,'VariableNames',{'participant_id','site','confound'});
seecat.io.write_tsv(P,fullfile(cfg.input_dir,'participants.tsv'));
effect = zeros(4,6);
effect(1:4) = [10,4,3,2.5];
hdr = struct('dim',[4 6 1],'mat',diag([2 2 2 1]));
for i = 1:6
    d = fullfile(cfg.input_dir,char(sub(i)),'anat'); mkdir(d);
    y = 10 + mod(i-1,3)-1 + (i>3)*effect;
    y(5) = 0; y(6) = 9;
    f = fullfile(d,[char(sub(i)) '_space-IXI549Space_desc-metric_T1w.nii']);
    seecat.io.write_nii(y,hdr,f);
end
tc.TestData.cfg = cfg;
end

function teardownOnce(tc)
rmdir(tc.TestData.root,'s');
end

function testCountsAndGrid(tc)
R = seecat.harmonize.analyze(tc.TestData.cfg);
tc.verifyEqual(R.df,[1 4]);
tc.verifyEqual(R.n_tested,22);
tc.verifyEqual(R.n_excluded_variance,1);
tc.verifyEqual(R.F(1:4)',1.5*[10,4,3,2.5].^2,'AbsTol',1e-9);
tc.verifyEqual(R.counts,[4 2 1 1 1]);
tc.verifyEqual(R.fwe_method,'Bonferroni');
tc.verifyEqual(R.hdr.mat,diag([2 2 2 1]),'AbsTol',1e-5);
cfg = tc.TestData.cfg;
cfg.subjects = {'01','02','03'};
tc.verifyError(@() seecat.harmonize.analyze(cfg),'SeeCAT:analyze');
cfg = tc.TestData.cfg;
cfg.covariates = {'confound'};
tc.verifyError(@() seecat.harmonize.analyze(cfg),'SeeCAT:analyze');
end

function testPanelAndViewer(tc)
cfg = tc.TestData.cfg;
fig = uifigure('Visible','off');
cleanup = onCleanup(@() delete(fig));
h = seecat.gui.form(uipanel(fig),seecat.harmonize.gui(),cfg,false);
tc.verifyEqual(h.sections(1:3),{'Input','Analyze','Model'});
a = findall(fig,'Text','Analyze','Type','uibutton');
v = findall(fig,'Text','Viewer','Type','uibutton');
tc.verifyEqual(char(v.Enable),'off');
a.ButtonPushedFcn(a,[]);
tbl = findall(fig,'Type','uitable');
tc.assertEqual(char(v.Enable),'on');
tc.verifyEqual(cell2mat(tbl.Data(:,2))',[4 2 1 1 1]);
v.ButtonPushedFcn(v,[]);
w = findall(groot,'Type','figure','Name','SeeCAT Viewer - Site effect - Voxel FDR q < 0.05 (BH)');
tc.assertNumElements(w,1);
delete(w);
site = findall(fig,'Type','uieditfield','Value','site');
site.Value = 'missing_site';
site.ValueChangedFcn(site,[]);
tc.verifyEqual(char(v.Enable),'off');
tc.verifyEmpty(tbl.Data);
a.ButtonPushedFcn(a,[]);
tc.verifyEqual(char(v.Enable),'off');
tc.verifyEmpty(tbl.Data);
R = seecat.harmonize.analyze(cfg);
app = seecat.harmonize.view_analysis(R,1);
f = app.model.layers(1).file;
tc.verifyEqual(nnz(app.model.layers(1).shown),R.counts(1));
delete(app.fig); clear app
tc.verifyFalse(isfile(f));
end

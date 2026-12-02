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

function testPublishedComparisonAndViewer(tc)
cfg = tc.TestData.cfg;
root = tempname; mkdir(root);
clean = onCleanup(@() rmdir(root,'s'));
cfg.output_dir = fullfile(root,'out'); cfg.work_dir = fullfile(root,'work');
cfg.method = 'lm'; cfg.n_workers = 0;
fig = uifigure('Visible','off');
figClean = onCleanup(@() delete(fig));
h = seecat.gui.form(uipanel(fig),seecat.harmonize.gui(),cfg,false);
cfg = h.get(cfg);
tc.verifyError(@() seecat.harmonize.analyze(cfg,true),'SeeCAT:analyze');
summary = seecat.run(cfg);
tc.assertEqual(summary.status,{'ok'},strjoin(summary.message));
R = seecat.harmonize.analyze(cfg,true);
tc.verifyEqual(R.after.index,R.index);
tc.verifyEqual(R.counts,[4 2 1 1 1]);
tc.verifyEqual(R.after.counts,zeros(1,5));
tc.verifyEqual(R.eta2(1),150/154,'AbsTol',1e-10);
tc.verifyEqual(R.delta_eta2,-R.eta2,'AbsTol',1e-10);
compare = findall(fig,'Type','uibutton','Text','Compare before / after');
compare.ButtonPushedFcn(compare,[]);
counts = findall(fig,'Type','uitable');
tc.assertSize(counts.Data,[5 3]);
tc.verifyEqual(cell2mat(counts.Data(:,2:3)),[R.counts;R.after.counts]');
v = findall(fig,'Text','Viewer','Type','uibutton');
v.ButtonPushedFcn(v,[]);
w = findall(groot,'Type','figure','Name','SeeCAT Viewer - Site effect - Change in partial eta squared (after - before)');
tc.assertNumElements(w,1); delete(w);
app = seecat.harmonize.view_analysis(R,13);
tc.verifyEqual(app.model.layers(1).shown(R.index),double(single(R.delta_eta2)));
tc.verifyEqual([app.model.layers.visible],[true false false]);
app.layers.Value = 2;
app.layers.ValueChangedFcn(app.layers,[]);
tc.verifyEqual([app.model.layers.visible],[false true false]);
tc.verifyEqual(app.model.layers(2).shown(R.index),double(single(R.eta2)));
delete(app.fig);
[unit,planned] = seecat.harmonize.plan(cfg);
[~,marker,stamp] = seecat.harmonize.corrected_paths(unit,planned);
old = jsondecode(stamp);
old.config_hash = seecat.util.hash(rmfield(planned,{'n_workers','overwrite','keep_work','dered_store_id_hashes'}));
seecat.util.write_json(marker,old);
tc.verifyEqual(seecat.harmonize.analyze(cfg,true).counts,R.counts);
old.config_hash = seecat.util.hash(rmfield(planned,{'n_workers','overwrite','keep_work','dered_store_id_hashes','dered_validation_dir'}));
seecat.util.write_json(marker,old);
tc.verifyEqual(seecat.harmonize.analyze(cfg,true).counts,R.counts);
cfg.ref_site = 'A';
tc.verifyError(@() seecat.harmonize.analyze(cfg,true),'SeeCAT:analyze');
end

function testProtectedGroupAndPublishedPairing(tc)
root = tempname; mkdir(root);
clean = onCleanup(@() rmdir(root,'s'));
cfg = seecat.config('harmonize');
cfg.input_dir = fullfile(root,'in'); mkdir(cfg.input_dir);
cfg.output_dir = fullfile(root,'out'); cfg.work_dir = fullfile(root,'work');
cfg.method = 'lm'; cfg.mask = 'brain'; cfg.maps = struct('desc','metric');
cfg.n_workers = 0; cfg.covariates = {'group'};
sub = compose('sub-%02d',(1:8)'); site = repelem(["A";"B"],4);
group = repmat([0;0;1;1],2,1); noise = repmat([-1;1],4,1);
P = table(sub,site,group,'VariableNames',{'participant_id','site','group'});
seecat.io.write_tsv(P,fullfile(cfg.input_dir,'participants.tsv'));
hdr = struct('dim',[2 2 1],'mat',eye(4));
for i = 1:8
    dirName = fullfile(cfg.input_dir,char(sub(i)),'anat'); mkdir(dirName);
    sample = 20 + 8*group(i) + noise(i);
    y = [sample + 7*(site(i)=="B"), sample; sample, 20];
    f = fullfile(dirName,[char(sub(i)) '_desc-metric_T1w.nii.gz']);
    seecat.io.write_nii(y,hdr,f);
end
summary = seecat.run(cfg);
tc.assertEqual(summary.status,{'ok'},strjoin(summary.message));
R = seecat.harmonize.analyze(cfg,true);
tc.verifyEqual(R.n_tested,3); tc.verifyEqual(R.after.n_tested,3);
tc.verifyGreaterThan(R.eta2(1),0.9); tc.verifyLessThan(R.after.eta2(1),1e-10);
tc.verifyEqual(R.df,[1 5]); tc.verifyEqual(R.counts(1),1);
[u,planned] = seecat.harmonize.plan(cfg);
paths = seecat.harmonize.corrected_paths(u,planned);
vol = seecat.io.read_nii(paths);
amp = mean(vol(1,1,1,group==1))-mean(vol(1,1,1,group==0));
tc.verifyEqual(amp,8,'AbsTol',1e-6);
json = regexprep(paths{1},'\.nii\.gz$','.json');
meta = jsondecode(fileread(json)); meta.Sources = {'wrong source'};
seecat.util.write_json(json,meta);
tc.verifyError(@() seecat.harmonize.analyze(cfg,true),'SeeCAT:analyze');
end

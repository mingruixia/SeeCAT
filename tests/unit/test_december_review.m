function tests = test_december_review
tests = functiontests(localfunctions);
end

function setupOnce(~)
addpath(fullfile(fileparts(mfilename('fullpath')),'..','..','SeeCAT'));
end

function testFilteredResidualDimension(tc)
rng(1);
T=60; R=randn(T,26); Y=randn(T,3);
opt=struct('tr',2,'detrend_order',1,'band',[0.01 0.1],'bad',false(T,1),'interp','spline');
tc.verifyError(@() seecat.denoise.clean(Y,R,opt),'SeeCAT:denoise');
opt.band=[0.249 0.2499];
tc.verifyError(@() seecat.denoise.clean(Y,R(:,1),opt),'SeeCAT:denoise');
opt.bad(4:6)=true; opt.band=[0.01 0.1];
[~,info]=seecat.denoise.clean(Y,R(:,1),opt);
tc.verifyGreaterThan(info.residual_rank,0);
tc.verifyLessThan(info.residual_rank,info.dof);
end

function testFilteredRankBoundary(tc)
t = (0:63)';
Y = cos(2*pi*t/64);
% Five positive Fourier bins and their conjugates leave ten real dimensions.
opt = struct('tr',1,'detrend_order',0,'band',[1 5]/64,'interp','spline');
[~,info] = seecat.denoise.clean(Y,zeros(64,0),opt);
tc.verifyEqual(info.residual_rank,10);
tc.verifyError(@() seecat.denoise.clean(Y,sin(2*pi*t/64),opt),'SeeCAT:denoise');
end

function testComBatPreservesUnidentifiableColumns(tc)
rng(17); site=repelem([1;2],4);
Y=randn(8,30)+site; Y(:,1)=4; Y(:,2)=site;
for options={struct(),struct('eb',false),struct('mean_only',true), ...
        struct('parametric',false),struct('ref',1)}
    opt=options{1};
    [H,est]=seecat.harmonize.combat(Y,site,[],opt);
    tc.verifyEqual(H(:,1:2),Y(:,1:2));
    tc.verifyEqual(H(:,3:end),seecat.harmonize.combat(Y(:,3:end),site,[],opt),'AbsTol',1e-10);
    tc.verifyEqual(size(est.gamma_star),[2 30]);
    C=seecat.harmonize.covbat(Y,site,[],opt);
    tc.verifyEqual(C(:,1:2),Y(:,1:2));
end
tc.verifyEqual(seecat.harmonize.covbat(Y(:,1:2),site),Y(:,1:2));
end

function testDisconnectedAffinity(tc)
for kernel={'none','cosine'}
    opt=struct('kernel',kernel{1},'n_components',2,'sparsity',0.9);
    tc.verifyError(@() seecat.gradient.embed(eye(20),opt),'SeeCAT:gradient');
end
end

function testFTail(tc)
f=[1 100 Inf]; p=seecat.stat.f_tail(f,2,100);
tc.verifyEqual(p,(1+f/50).^-50,'RelTol',1e-13);
X=[eye(3);zeros(100,3)]; y=zeros(103,1); y(2)=sqrt(200); y(4)=10;
c=struct('name','Ftail','type','F','weights',[0 1 0;0 0 1]);
G=seecat.stat.glm(y,X,c);
tc.verifyEqual(G.con.p,3^-50,'RelTol',1e-13);
tc.verifyEqual(G.con.z,sqrt(2)*erfcinv(2*3^-50),'AbsTol',1e-10);
end

function testHelperInvalidatesStep(tc)
d=tempname; mkdir(d); addpath(d); clean=onCleanup(@() leave(d));
put(fullfile(d,'seecat_probe_step.m'),sprintf('function c=seecat_probe_step(c,~,~)\nc.value=seecat_probe_helper();\nend\n'));
put(fullfile(d,'seecat_probe_helper.m'),sprintf('function v=seecat_probe_helper()\nv=seecat_probe_leaf();\nend\n'));
h=fullfile(d,'seecat_probe_leaf.m'); put(h,sprintf('function v=seecat_probe_leaf()\nv=1;\nend\n'));
rehash; ctx=struct('work_dir',fullfile(d,'work'),'files',struct());
a=seecat.util.run_step(ctx,'probe',@seecat_probe_step,struct());
put(h,sprintf('function v=seecat_probe_leaf()\nv=200;\nend\n')); clear seecat_probe_leaf; rehash;
b=seecat.util.run_step(ctx,'probe',@seecat_probe_step,struct());
tc.verifyEqual([a.value,b.value],[1 200]);
end

function testNormalizationPreservesSegmentedMap(tc)
folder = tempname; mkdir(folder);
old = pwd;
cleanup = onCleanup(@() leaveNormalization(old,folder));
cd(fullfile(fileparts(which('seecat.prep.run_unit')),'private'));
ctx = struct('work_dir',folder,'tr',2,'files',struct());
ref = struct('dim',[8 8 8],'mat',eye(4));
for k = {'c1','c2','c3','native_wm','native_csf','bold'}
    key = k{1};
    ctx.files.(key) = fullfile(folder,[key 'T1.nii']);
    data = ones(ref.dim);
    if strcmp(key,'bold'), data = cat(4,data,2*data); end
    seecat.io.write_nii(data,ref,ctx.files.(key));
end
segmented = fullfile(folder,'wc1T1.nii');
ref.mat = diag([1.5 1.5 1.5 1]);
seecat.io.write_nii(ones(ref.dim),ref,segmented);
h = seecat.util.file_md5(segmented);
ctx.files.deform = fullfile(folder,'y_T1.nii');
n = nifti; n.dat = file_array(ctx.files.deform,[8 8 8 1 3],'FLOAT32-LE');
n.mat = eye(4); n.mat0 = eye(4); create(n);
[x,y,z] = ndgrid(1:8); n.dat(:,:,:,1,1)=x; n.dat(:,:,:,1,2)=y; n.dat(:,:,:,1,3)=z;
ctx = step_normalise(ctx,struct('voxel_size',2,'bounding_box',[1 1 1;7 7 7]),[]);
tc.verifyEqual(seecat.util.file_md5(segmented),h);
a = spm_vol(ctx.files.wc1);
tc.verifyEqual(sqrt(sum(a.mat(1:3,1:3).^2,1)),[2 2 2],'AbsTol',1e-6);
tc.verifyNumElements(spm_vol(ctx.files.wbold),2);
end

function leaveNormalization(old,folder)
cd(old); rmdir(folder,'s');
end

function testDatasetLinks(tc)
d=tempname;mkdir(d); clean=onCleanup(@() rmdir(d,'s'));
out=fullfile(d,'derivatives'); raw=fullfile(d,'raw data'); mkdir(raw);
seecat.bids.write_description(out,raw);
f=fullfile(out,'dataset_description.json');original=fileread(f);
original=strrep(original,'"DatasetLinks"', '"Custom":["kept"],"DatasetLinks"');
put(f,original);
seecat.bids.write_description(out,out,'seecat');
j=jsondecode(fileread(f));tc.verifySubstring(fileread(f),'"Custom":["kept"]');tc.verifyEqual(j.DatasetLinks.seecat,'.');
tc.verifyEqual(char(java.io.File(java.net.URI(j.DatasetLinks.raw)).getCanonicalPath()),seecat.util.canonical_path(raw));
end

function testNestedDatasetLinks(tc)
d = tempname; mkdir(d); clean = onCleanup(@() rmdir(d,'s'));
raw = fullfile(d,'raw'); mkdir(raw);
f = fullfile(d,'dataset_description.json');
nested = '"Custom":{"DatasetLinks":{"nested":"inner"},"list":[{"text":"brace } and [ inside"}]}';
for top = {'',',"DatasetLinks":{"existing":"../other"}'}
    put(f,['{' nested top{1} ',"GeneratedBy":[{"Name":"example"}]}']);
    seecat.bids.write_description(d,raw,'raw');
    first = fileread(f);
    meta = jsondecode(first);
    tc.verifySubstring(first,nested);
    tc.verifySubstring(first,'"GeneratedBy":[{"Name":"example"}]');
    tc.verifyEqual(meta.Custom.DatasetLinks.nested,'inner');
    tc.verifyFalse(isfield(meta.Custom.DatasetLinks,'raw'));
    tc.verifyEqual(char(java.io.File(java.net.URI(meta.DatasetLinks.raw)).getCanonicalPath()), ...
        seecat.util.canonical_path(raw));
    if ~isempty(top{1}), tc.verifyEqual(meta.DatasetLinks.existing,'../other'); end
    seecat.bids.write_description(d,raw,'raw');
    tc.verifyEqual(fileread(f),first);
end
end

function leave(d)
rmpath(d); clear seecat_probe_helper seecat_probe_step seecat_probe_leaf; rmdir(d,'s');
end

function put(f,s)
fid=fopen(f,'w'); c=onCleanup(@() fclose(fid)); fprintf(fid,'%s',s);
end

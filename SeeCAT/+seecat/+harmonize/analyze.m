function R = analyze(cfg,compare)
% ANALYZE  Voxelwise omnibus site F test of the selected input maps, optionally compared to a completed run.
%   R = seecat.harmonize.analyze(cfg); seecat.harmonize.view_analysis(R,4);
%   R = seecat.harmonize.analyze(cfg,true);  % before, R.after and signed R.delta_eta2
% Rows of R.keep correspond to R.index on the original NIfTI grid.
if nargin < 2, compare = false; end
if strcmp(cfg.method,'heron')
    error('SeeCAT:analyze','HERON produces normalized image stacks without NIfTI spatial metadata. Analyze requires registered NIfTI maps.');
end
if compare && strcmp(cfg.method,'dered')
    error('SeeCAT:analyze','DeRed uses matched PNG slices. Evaluate independent paired travellers against their target-site scans.');
end
if isempty(fieldnames(cfg.maps))
    error('SeeCAT:analyze','Select one registered 3-D NIfTI map per participant in Input. DeRed PNG slices alone do not define a multisite voxel grid.');
end
if compare
    [unit,cfg] = seecat.harmonize.plan(seecat.config(cfg));
    maps = unit.maps;
    dropped = unit.dropped;
    [corrected,marker,stamp] = seecat.harmonize.corrected_paths(unit,cfg);
else
    cols = unique([{cfg.site}, cfg.covariates(:)', cfg.nonlinear(:)'],'stable');
    [maps,dropped] = seecat.bids.select_maps(cfg.input_dir,seecat.bids.map_selector(cfg), ...
        cfg.subjects,cfg.participants,cols,cfg.qc_exclusions);
end
n = height(maps);
if n == 0 || numel(unique(maps.sub)) ~= n
    error('SeeCAT:analyze','Select one independent map per participant. Narrow the map, session or run selection.');
end
[sites,~,sid] = unique(string(maps.(cfg.site)));
if numel(sites) < 2
    error('SeeCAT:analyze','The selected participants must come from at least two sites.');
end
[mod,names] = seecat.harmonize.kept_effects(maps,cfg);
if any(~isfinite(mod(:)))
    error('SeeCAT:analyze','Covariate values must be finite.');
end
% Center and scale nuisance columns for a numerically stable design.
mod = mod - mean(mod,1);
mod = mod ./ max(vecnorm(mod),eps);
siteColumns = double(sid == 2:numel(sites));
X = [ones(n,1),mod,siteColumns];
if rank(X) < size(X,2) || size(X,2) >= n
    error('SeeCAT:analyze','Site and covariates must be estimable with residual degrees of freedom. Check confounded or redundant columns.');
end
spaces = cell(n,1);
for i = 1:n
    ent = seecat.bids.parse_name(maps.path{i});
    spaces{i} = '';
    if isfield(ent,'space'), spaces{i} = ent.space; end
end
if numel(unique(spaces)) ~= 1
    error('SeeCAT:analyze','Select maps in a single named space.');
end
[vol,V] = seecat.io.read_nii(maps.path,'Class','single');
if numel(V) ~= n
    error('SeeCAT:analyze','Each participant must supply a single 3-D NIfTI map.');
end
hdr = V(1);
mask = seecat.harmonize.analysis_mask(cfg.mask,hdr) & all(isfinite(vol) & vol~=0,4);
if compare
    [post,PV] = seecat.io.read_nii(corrected,'Class','single');
    if numel(PV) ~= n || ~isequal(hdr.dim,PV(1).dim) || max(abs(hdr.mat(:)-PV(1).mat(:))) > 1e-4
        error('SeeCAT:analyze','Corrected maps must match the input voxel grid and contain one volume per participant.');
    end
    % A zero in a corrected map can be a genuine harmonized value.
    mask = mask & all(isfinite(post),4);
end
if ~any(mask(:)), error('SeeCAT:analyze','No common finite voxels remain in the selected input mask.'); end
contrast = struct('name','Site','type','F','weights',[zeros(size(siteColumns,2),1+size(mod,2)),eye(size(siteColumns,2))]);
[G,valid] = fitMaps(vol,mask,X,contrast);
clear vol
if compare
    [postG,postValid] = fitMaps(post,mask,X,contrast);
    clear post
    valid = valid & postValid;
end
if ~any(valid), error('SeeCAT:analyze','No common testable voxels have residual variance after fitting site and covariates.'); end
indices = find(mask);
mask(indices(~valid)) = false;
df = [size(siteColumns,2),n-size(X,2)];
R = summarize(G,valid,mask,hdr,df);
if compare
    after = summarize(postG,valid,mask,hdr,df);
    if ~strcmp(R.fwe_method,after.fwe_method)
        R = bonferroni(R);
        after = bonferroni(after);
    end
    R.after = after;
    R.delta_eta2 = after.eta2 - R.eta2;
    if ~isfile(marker) || ~strcmp(fileread(marker),stamp)
        error('SeeCAT:analyze','The harmonization run changed during comparison. Compare again after it finishes.');
    end
end
R.sites = cellstr(sites);
R.site_counts = accumarray(sid,1);
R.covariates = names;
R.dropped = dropped;
R.hdr = hdr;
R.space = spaces{1};
end

function [G,valid] = fitMaps(vol,mask,X,contrast)
Y = reshape(vol,[],size(X,1));
Y = double(Y(mask(:),:)');
Y = Y - mean(Y,1);
G = seecat.stat.glm(Y,X,contrast);
valid = G.ResSS > sum(Y.^2,1) * (max(size(X))*eps)^2;
end

function R = summarize(G,valid,mask,hdr,df)
R.index = find(mask);
R.F = G.con.stat(valid)';
R.df = df;
df1 = R.df(1); df2 = R.df(2);
p = betainc(df2 ./ (df2 + df1*R.F),df2/2,df1/2);
m = numel(p);
sorted = sort(p);
last = find(sorted < 0.05*(1:m)'/m,1,'last');
bh = false(m,1);
if ~isempty(last), bh = p <= sorted(last); end
fwe = p < 0.05/m;
R.fwe_method = 'Bonferroni';
% RFT requires three-dimensional spatial variation in the residual field.
if all(hdr.dim > 1) && m > 1
    G.res = G.res(:,valid);
    G.ResSS = G.ResSS(valid);
    smooth = seecat.stat.smoothness(G,mask,hdr);
    if any(isfinite(smooth.RPV) & smooth.RPV>0) && all(isfinite(smooth.R)) && all(smooth.FWHM>0)
        u = spm_uc(0.05,R.df,'F',smooth.R,1,m);
        if isscalar(u) && isreal(u) && isfinite(u) && u>0
            fwe = R.F > u;
            R.fwe_method = 'SPM voxel FWE';
        end
    end
end
R.keep = [p < [0.05 0.01 0.001],bh,fwe];
R.labels = {'Uncorrected p < 0.05','Uncorrected p < 0.01','Uncorrected p < 0.001', ...
    'Voxel FDR q < 0.05 (BH)',['Voxel FWE p < 0.05 (' R.fwe_method ')']};
R.counts = sum(R.keep,1);
R.n_tested = m;
R.n_excluded_variance = nnz(~valid);
R.eta2 = 1 - df2 ./ (df2 + df1 * R.F);
R.bonferroni = p < 0.05/m;
end

function R = bonferroni(R)
R.keep(:,5) = R.bonferroni;
R.counts(5) = nnz(R.bonferroni);
R.fwe_method = 'Bonferroni';
R.labels{5} = 'Voxel FWE p < 0.05 (Bonferroni)';
end

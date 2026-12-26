function result = gamlss_run(Y,maps,mask,hdr,unit,cfg,log)
% Publish model coefficients and fit diagnostics on the original voxel grid.
D = seecat.stat.gamlss_design(cfg,maps);
log('Fitting %s GAMLSS to %d maps and %d voxels.',cfg.gamlss_family,height(maps),nnz(mask));
workers = 0;
if (numel(D)==4 || size(D(2).X,2)>1) && ~isequal(cfg.n_workers,0) && license('test','Distrib_Computing_Toolbox') && exist('gcp','file')
    pool = gcp('nocreate');
    if ~isempty(pool)
        workers = pool.NumWorkers;
        if isnumeric(cfg.n_workers), workers = min(workers,cfg.n_workers); end
    end
end
if workers>0, log('GAMLSS voxel fits use up to %d parallel workers.',workers); end
[b,dev,status,diagValues] = seecat.stat.gamlss_fit(Y,D,workers);
counts = [nnz(status==1),nnz(status==2),nnz(status==3)];
if counts(1)==0
    error('SeeCAT:stat','No successful GAMLSS fits (%d degenerate, %d unconverged). Check the maps, mask and model complexity.',counts(2),counts(3));
end
if ~isfolder(unit.work_dir), mkdir(unit.work_dir); end
out = fullfile('group',cfg.name);
pub = struct('output_dir',cfg.output_dir,'work_dir',unit.work_dir,'manifest',unit.manifest);
tableOut = maps(:,{'path','sub'});
info = struct('Family',cfg.gamlss_family,'Design','gamlss','Observations',height(maps), ...
    'CandidateVoxels',nnz(mask),'Converged',counts(1),'Degenerate',counts(2),'Unconverged',counts(3), ...
    'Dropped',{unit.dropped},'Software',['SeeCAT ' seecat.version()]);
info.ModelVersion = 2;
info.DiagnosticsPolicy = ['Status 2 includes exact fits on tested shrinking scale layers. ' ...
    'Status 3 includes a mode shared by at least a third of observations (minimum 3) for sinh-arcsinh, ' ...
    'an unresolved better start, extreme relative scale or an ill-conditioned Hessian. ' ...
    'Finite multi-start checks do not guarantee global optimality.'];
info.Coverage = unit.coverage;
info.AdditionalMissingCodes = cfg.gamlss_missing;
info.ScaleConvention = 'Predictor SD uses n-1. Spline uses x and d_j - d_(K-1), d_j=((x-k_j)_+^3-(x-k_K)_+^3)/(k_K-k_j).';
info.Sources = sourceUris(cfg,maps.path);
links = {'identity','log','identity','log'};
devianceDescription = 'Minus twice the maximized log likelihood';
aicDescription = 'AIC: deviance plus twice the number of coefficients';
info.Estimation = 'Maximum likelihood';
if strcmp(cfg.gamlss_family,'sinh_arcsinh')
    info.Estimation = 'Penalized likelihood';
    info.Penalty = ['Half the sample mean of squared link-predictor deviations from the ' ...
        'constant-scale Gaussian fit, summed over location, log scale, skewness and log tailweight. ' ...
        'Location is standardized by the voxel response SD (divisor n). ' ...
        'The penalty is added to the total negative log likelihood.'];
    devianceDescription = 'Minus twice the raw log likelihood at the penalized estimate';
    aicDescription = 'Nominal score: raw deviance plus twice the coefficient count at a penalized estimate';
end
row = 0;
for k = 1:numel(D)
    param = D(k).parameter;
    terms = D(k).names;
    info.Parameters.(param) = struct('Predictors',{cfg.(['gamlss_' param])},'Terms',{terms},'Link',links{k},'Encoding',{D(k).encoding});
    for j = 1:numel(terms)
        row = row+1;
        col = sprintf('%s%02d',param,j);
        tableOut.(col) = D(k).X(:,j);
        put(b(row,:),['desc-' col '_stat-beta_statmap'],struct('Parameter',param, ...
            'Link',links{k},'Term',terms{j},'DesignColumn',col,'Family',cfg.gamlss_family,'Estimation',info.Estimation),'float64');
    end
end
diagnostics = {'TiedFraction','MinSigma','MaxSigma','Objective','ObjectiveSpread','Starts'};
info.Diagnostics = 'Duplicate fraction, sigma range, total negative log likelihood including penalty, multi-start spread and number of starts. Interpret only with fit status.';
for j = 1:numel(diagnostics)
    put(diagValues(j,:),['desc-gamlss' diagnostics{j} '_statmap'],struct('Description',diagnostics{j}),'float64');
end
put(dev,'desc-gamlss_stat-deviance_statmap',struct('Description',devianceDescription),'float64');
put(dev+2*row,'desc-gamlss_stat-aic_statmap',struct('Description',aicDescription),'float64');
put(ones(1,nnz(mask),'uint8'),'desc-mask_mask',struct('Description','GAMLSS analysis mask'),'uint8');
put(status,'desc-gamlssFitStatus_dseg',struct('Description', ...
    '0 outside mask, 1 converged, 2 constant, exact fit or unbounded scale, 3 unstable, excessive ties or convergence failure'),'uint8');
labels = table((1:3)',{'converged';'degenerate';'unconverged'},'VariableNames',{'index','name'});
tsv = fullfile(unit.work_dir,'fit_status.tsv');
seecat.io.write_tsv(labels,tsv);
seecat.util.publish_output(tsv,fullfile(out,[cfg.name '_desc-gamlssFitStatus_dseg.tsv']),[],pub);
tsv = fullfile(unit.work_dir,'design.tsv');
seecat.io.write_tsv(tableOut,tsv);
seecat.util.publish_output(tsv,fullfile(out,[cfg.name '_design.tsv']),[],pub);
report = fullfile(unit.work_dir,'report.json');
seecat.util.write_json(report,info);
seecat.util.publish_output(report,fullfile(out,[cfg.name '_report.json']),[],pub);
log('GAMLSS: %d converged, %d degenerate, %d unconverged.',counts(1),counts(2),counts(3));
result = struct('n_maps',height(maps),'n_voxels',counts(1),'n_degenerate',counts(2),'n_unconverged',counts(3));

    function put(values,stem,meta,dtype)
        vol = zeros(size(mask),'like',values);
        vol(mask) = values;
        file = [cfg.name '_' stem];
        local = fullfile(unit.work_dir,[file '.nii']);
        seecat.io.write_nii(vol,hdr,local,'DataType',dtype);
        meta.Sources = info.Sources;
        seecat.util.publish_output(local,fullfile(out,[file '.nii.gz']),meta,pub);
    end
end

function uris = sourceUris(cfg,paths)
[input,inputKey] = seecat.util.canonical_path(cfg.input_dir);
[~,outputKey] = seecat.util.canonical_path(cfg.output_dir);
name = '';
if strcmp(inputKey,outputKey)
    seecat.bids.write_description(cfg.output_dir);
else
    % One results folder can hold independent models from different inputs.
    key = seecat.util.hash(inputKey);
    name = ['statSource' key];
    seecat.bids.write_description(cfg.output_dir,input,name,true);
end
listing = dir(cfg.input_dir);
root = java.io.File(listing(1).folder).toPath().normalize();
uris = cell(size(paths));
for i = 1:numel(paths)
    path = java.io.File(paths{i}).toPath().normalize();
    rel = strrep(char(root.relativize(path).toString()),'\','/');
    if isempty(rel) || strcmp(rel,'..') || startsWith(rel,'../')
        error('SeeCAT:stat','Source image is outside the selected derivatives folder: %s',paths{i});
    end
    uri = java.net.URI('bids',[name ':' rel],[]);
    uris{i} = char(uri.toASCIIString());
end
end

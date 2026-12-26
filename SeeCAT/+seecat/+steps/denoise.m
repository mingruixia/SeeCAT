function ctx = denoise(ctx, opt, log)
% DENOISE  Pipeline step: denoise a BOLD series with its confounds table.
%   ctx = seecat.util.run_step(ctx, 'denoise', @seecat.steps.denoise, opt, log)
%
% Uses ctx.files.wbold (4D), ctx.files.mask_brain, ctx.files.confounds
% (fMRIPrep column names), ctx.tr and, if present, ctx.first_frame (frames
% before it are skipped, e.g. non-steady-state volumes kept in an fMRIPrep
% series). OPT has the denoise and censor options.
%
% seecat.denoise.clean does the work: flagged frames (motion_outlier_*
% columns) are interpolated, data and regressors band-passed together, and
% the model fitted on good frames. The voxel's mean is added back so the
% image stays readable; voxels outside the mask are 0. Writes
% <work_dir>/denoised.nii and sets ctx.files.denoised and
% ctx.denoise_columns. Shared by the prep and fmriprep pipelines.

d = opt.denoise;
T = seecat.io.read_tsv(ctx.files.confounds);
[R, cols] = seecat.denoise.select_regressors(T, d.regressors, d.acompcor_n);
bad = [];
if ~strcmp(opt.censor.mode, 'none')
    vars = T.Properties.VariableNames;
    outl = vars(~cellfun(@isempty, regexp(vars, '^motion_outlier_\d+$', 'once')));
    bad = false(height(T), 1);
    for k = 1:numel(outl)
        flag = T.(outl{k});
        if ~isnumeric(flag) || any(~ismember(flag,[0 1])), error('SeeCAT:denoise','Invalid outlier flags in %s.',outl{k}); end
        bad = bad | flag>0;
    end
end

first = 1;
if isfield(ctx, 'first_frame')
    first = ctx.first_frame;
end
[Y, V] = seecat.io.read_nii(ctx.files.wbold, 'Class', 'single');
Y = Y(:, :, :, first:end);
if size(Y, 4) ~= height(T)
    error('SeeCAT:denoise', 'The BOLD series has %d frames but the confounds table %d.', size(Y, 4), height(T));
end
dim = size(Y);
nT = dim(4);
[brain,M] = seecat.io.read_nii(ctx.files.mask_brain);
if numel(M)~=1 || ~isequal(M.dim,V(1).dim) || any(~isfinite(M.mat(:))) || ...
        any(arrayfun(@(v) any(~isfinite(v.mat(:))) || max(abs(v.mat(:)-M.mat(:)))>1e-4,V))
    error('SeeCAT:denoise','Mask and BOLD grids differ. Align the mask with nearest-neighbour resampling first.');
end
good = true(nT,1);
if ~isempty(bad), good = ~bad; end
if ~any(good), error('SeeCAT:denoise','No usable frames.'); end
mask = isfinite(brain) & brain>0 & all(Y(:,:,:,good)~=0 & isfinite(Y(:,:,:,good)),4);
if ~any(mask(:)), error('SeeCAT:denoise','Empty mask on the usable frames.'); end
log('coverage based on %d observed frames, mode %s, interpolated frames %d',nnz(good),opt.censor.mode,nnz(~good));
Y = reshape(Y, [], nT)';
y = Y(:, mask(:));
clear Y
[e, info] = seecat.denoise.clean(y, R, struct('tr', ctx.tr, 'detrend_order', d.detrend_order, ...
    'band', d.band, 'bad', bad, 'interp', opt.censor.interp));
e = e + mean(y(good,:), 1);
out = zeros(prod(dim(1:3)), nT, 'single');
out(mask(:), :) = e';
f = fullfile(ctx.work_dir, 'denoised.nii');
seecat.io.write_nii(reshape(out, dim), V(1), f, 'TR', ctx.tr);
ctx.files.denoised = f;
ctx.denoise_columns = cols;
log('denoise: %d confounds + trend order %d, %d good frames, %d regression dof, filtered residual rank %d', ...
    numel(cols), d.detrend_order, info.n_good, info.dof, info.residual_rank);
end

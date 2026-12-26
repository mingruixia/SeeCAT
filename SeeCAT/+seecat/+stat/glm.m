function G = glm(Y, X, con, opt)
% GLM  Fit a linear model to every voxel and compute T/F contrasts.
%   G = seecat.stat.glm(Y, X, con)
%   G = seecat.stat.glm(Y, X, con, struct('V', V, 'Ximg', Ximg))
%
% Y    n x nVox data (one row per map)
% X    n x p design
% CON  struct array: name, type ('t' or 'F'), weights (k x p, k = 1 for T)
% OPT  V     n x n error covariance (from seecat.stat.reml; default I).
%            Data and design are whitened with W = V^(-1/2), with the small
%            entries of W set to 0 as in spm_spm, and the df follow SPM's
%            Satterthwaite approximation (trRV, trMV), so they can be
%            fractional.
%      Ximg  n x nVox x q image covariates: appended to X as columns p+1..p+q,
%            different at each voxel (CON weights then have p+q columns).
%
% G fields:
%   beta     (p[+q]) x nVox
%   res      n x nVox whitened residuals
%   ResSS    1 x nVox
%   trRV, trRVRV, erdf   residual traces and effective df
%   con(k)   name, type, weights, df ([1 erdf] or [df1 erdf]), stat (T or F),
%            effect (T only: c * beta), p (upper tail), z (same p)
% Estimability of each contrast is checked; an error names the contrast.

if nargin < 4
    opt = struct();
end
[n, nVox] = size(Y);
Y = double(Y);
X = double(X);
if isfield(opt, 'V') && ~isempty(opt.V)
    W = sqrtm(inv(opt.V));
    W = real(W) .* (abs(W) > 1e-6);           % as spm_spm
    Vw = W * opt.V * W';
else
    W = eye(n);
    Vw = eye(n);
end
% Vw is shared by every voxel. An exact identity has idempotent
% residual projection, so both residual traces equal its rank.
moments = struct();
if ~isequal(Vw,eye(n))
    moments.V2 = Vw * Vw;
    moments.trV = trace(Vw);
    moments.trV2 = trace(moments.V2);
end
hasImg = isfield(opt, 'Ximg') && ~isempty(opt.Ximg);

if ~hasImg
    KX = W * X;
    pKX = pinv(KX);
    KWY = W * Y;
    beta = pKX * KWY;
    res = KWY - KX * beta;
    [trRV, trRVRV] = traces(KX, pKX, Vw, moments, rank(KX));
    G = struct('beta', beta, 'res', res, 'ResSS', sum(res .^ 2, 1), ...
        'trRV', trRV, 'trRVRV', trRVRV, 'erdf', trRV ^ 2 / trRVRV);
    G.valid = estimableResiduals(KX,pKX,KWY,G.ResSS,trRV,trRVRV);
    ResMS = G.ResSS / trRV;
    ResMS(~G.valid) = NaN;
    for k = 1:numel(con)
        c = con(k);
        [stat,effect,df1] = contrast(c,KX,pKX,beta,KWY,ResMS,Vw);
        G.con(k) = finish(c.name,c.type,double(c.weights),[df1 G.erdf],stat,effect);
    end
    return
end

% Image covariates: one design per voxel, solved voxel by voxel. The
% residual traces, and so the df, are computed for every voxel (they differ
% when V is not the identity). The design rank must agree across voxels.
% seecat.stat.run_unit excludes voxels with constant or collinear image
% covariates. p values use each voxel's df; con.df(2) and
% G.erdf are the smallest (for random field theory, which takes one df).
q = size(opt.Ximg, 3);
p = size(X, 2) + q;
beta = zeros(p, nVox);
res = zeros(n, nVox);
stat = zeros(numel(con), nVox);
effect = zeros(numel(con), nVox);
df1 = zeros(numel(con), nVox);
erdfV = zeros(1, nVox);
trRVv = zeros(1, nVox);
trRVRVv = zeros(1, nVox);
valid = false(1,nVox);
for v = 1:nVox
    Xv = [X, reshape(opt.Ximg(:, v, :), n, q)];
    KX = W * Xv;
    pKX = pinv(KX);
    rankVoxel = rank(KX);
    if v == 1
        rk = rankVoxel;
    elseif rankVoxel ~= rk
        error('SeeCAT:stat', ['The design has rank %d at voxel %d but %d at voxel 1 (an image ' ...
            'covariate constant or collinear there); leave such voxels out first.'], rankVoxel, v, rk);
    end
    KWY = W * Y(:, v);
    b = pKX * KWY;
    r = KWY - KX * b;
    [trRV, trRVRV] = traces(KX, pKX, Vw, moments, rankVoxel);
    erdf = trRV ^ 2 / trRVRV;
    beta(:, v) = b;
    res(:, v) = r;
    trRVv(v) = trRV;
    trRVRVv(v) = trRVRV;
    erdfV(v) = erdf;
    rss = sum(r.^2);
    valid(v) = estimableResiduals(KX,pKX,KWY,rss,trRV,trRVRV);
    ResMS = rss / trRV;
    if ~valid(v), ResMS = NaN; end
    for k = 1:numel(con)
        [stat(k,v),effect(k,v),df1(k,v)] = contrast(con(k), KX, pKX, b, KWY, ResMS, Vw);
    end
end
G = struct('beta', beta, 'res', res, 'ResSS', sum(res .^ 2, 1), ...
    'trRV', min(trRVv), 'trRVRV', min(trRVRVv), 'erdf', min(erdfV), 'erdf_voxel', erdfV, 'valid',valid);
for k = 1:numel(con)
    c = con(k);
    G.con(k) = finish(c.name, c.type, c.weights, [max(df1(k, :)) G.erdf], stat(k, :), effect(k, :), ...
        [df1(k, :); erdfV]); %#ok<AGROW>
end
end

function [stat,eff,df1] = contrast(def, KX, pKX, beta, KWY, ResMS, Vw)
w = double(def.weights);
if size(w, 2) ~= size(KX, 2)
    error('SeeCAT:stat', 'Contrast %s has %d weights; the design has %d columns.', def.name, size(w, 2), size(KX, 2));
end
% Estimable: the weights lie in the row space of the design
if norm(w - w * pKX * KX, 'fro') > 1e-6 * max(1, norm(w, 'fro'))
    error('SeeCAT:stat', 'Contrast %s is not estimable with this design.', def.name);
end
if strcmpi(def.type, 't')
    Bcov = pKX * Vw * pKX';
    eff = w * beta;
    denom = w * Bcov * w';
    if ~(denom>0), error('SeeCAT:stat','Invalid T contrast variance.'); end
    stat = eff ./ sqrt(ResMS * denom);
    df1 = 1;
else
    % Extra sum of squares of the contrast's subspace of the design
    X1 = KX * pinv(KX' * KX) * w';
    % With orthonormal basis U, M = U*U'. The projected squared norm
    % and both traces can be computed in the contrast subspace.
    U = orth(X1);
    ESS = sum((U' * KWY) .^ 2, 1);
    C = U' * Vw * U;
    trMV = trace(C);
    if ~(trMV>0), error('SeeCAT:stat','Invalid F contrast rank.'); end
    trMVMV = trace(C * C);
    stat = (ESS / trMV) ./ ResMS;
    eff = nan(1, size(beta, 2));
    df1 = trMV ^ 2 / trMVMV;
end
end

function c = finish(name, type, w, df, stat, eff, dfVox)
% DFVOX (optional): 2 x nVox df of each voxel for its p value; DF is reported
bad = ~isfinite(stat);
stat(bad) = 0;
if nargin < 7
    dfVox = repmat(df(:), 1, numel(stat));
end
if strcmpi(type, 't')
    p = 1 - spm_Tcdf(stat, dfVox(2, :));
    pos = stat > 0;
    if any(pos)
        p(pos) = spm_Tcdf(-stat(pos), dfVox(2, pos));   % precise upper tail
    end
else
    p = seecat.stat.f_tail(stat,dfVox(1,:),dfVox(2,:));
end
p = max(p, realmin);
z = -spm_invNcdf(p);
stat(bad) = NaN; p(bad) = NaN; z(bad) = NaN;
c = struct('name', name, 'type', lower(type), 'weights', w, 'df', df, ...
    'stat', stat, 'effect', eff, 'p', p, 'z', z);
end

function [trRV, trRVRV] = traces(KX, pKX, Vw, moments, designRank)
if designRank>=size(KX,1)
    error('SeeCAT:stat','No residual degrees of freedom.');
end
if ~isfield(moments,'V2')
    trRV = size(KX,1) - designRank;
    trRVRV = trRV;
    return
end
B = pKX * Vw * KX;
trRV = moments.trV - trace(B);
trRVRV = moments.trV2 - 2 * trace(pKX * moments.V2 * KX) + trace(B * B);
end

function ok = estimableResiduals(X,P,Y,rss,tr1,tr2)
if ~(tr1>0 && tr2>0 && isfinite(tr1^2/tr2))
    error('SeeCAT:stat','Invalid effective residual degrees of freedom.');
end
ok = isfinite(rss) & rss > seecat.stat.residual_tol(X,P)^2 * sum(Y.^2,1);
end

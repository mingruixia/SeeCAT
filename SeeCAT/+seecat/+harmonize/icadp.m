function [H, info] = icadp(Y, site, L, protected, alpha, correction)
% ICA-DP for supplied subject ICA loadings. One-way ANOVA per component,
% The default Bonferroni test uses alpha = 0.05 across the ICA loadings.
% Alternatives are Benjamini-Hochberg ('fdr_bh') and uncorrected ('none').
if nargin < 5, alpha = 0.05; end
if nargin < 6, correction = 'bonferroni'; end
validateattributes(alpha,{'numeric'},{'scalar','real','>',0,'<',1},mfilename,'alpha');
n = size(Y, 1);
[~, ~, group] = unique(site(:));
counts = accumarray(group, 1);
if numel(group) ~= n || numel(counts) < 2 || any(counts < 2) || ...
        isempty(Y) || isempty(L) || size(L,1) ~= n || size(protected,1) ~= n || ...
        any(~isfinite([L protected]), 'all') || any(~isfinite(Y), 'all')
    error('SeeCAT:harmonize','ICA-DP needs finite matched rows, loadings and at least two subjects per site.');
end
L = double(L) - mean(double(L),1);
within = zeros(1,size(L,2));
between = within;
for k = 1:numel(counts)
    rows = L(group == k,:);
    centre = mean(rows,1);
    within = within + sum((rows-centre).^2,1);
    between = between + counts(k)*centre.^2;
end
df1 = numel(counts)-1;
df2 = n-numel(counts);
p = ones(size(within));
varying = (within + between) > 0;
% Upper tail of F via the incomplete beta, including exact site contrasts.
p(varying) = betainc(within(varying)./(within(varying)+between(varying)),df2/2,df1/2);
m = numel(p);
switch correction
    case 'bonferroni'
        adjusted = min(1,m*p);
        selected = find(p < alpha/m);
    case 'fdr_bh'
        [sorted,order] = sort(p);
        adjusted = ones(size(p));
        adjusted(order) = min(1,cummin(sorted.*(m./(1:m)),'reverse'));
        selected = find(adjusted <= alpha);
    case 'none'
        adjusted = p;
        selected = find(p < alpha);
    otherwise
        error('SeeCAT:harmonize','Unknown ICA-DP correction method.');
end
effects = L(:,selected);
keep = orth([ones(n,1), double(protected)]);
residual = effects - keep*(keep'*effects);
% Use the original loading scale to discard roundoff when a selected
% component lies entirely in the protected subspace.
[U,S,~] = svd(residual,'econ');
tol = max(size(L))*eps(max(norm(effects,'fro'),realmin));
basis = U(:,diag(S)>tol);
H = Y - basis*(basis'*Y);
info = struct('alpha',alpha,'correction',correction,'p_values',p,'adjusted_p_values',adjusted, ...
    'selected_components',selected,'removed_rank',size(basis,2));
end

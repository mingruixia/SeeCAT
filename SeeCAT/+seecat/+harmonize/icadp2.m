function [H,info] = icadp2(Y,site,A,protected,screen,ires)
% ICA_DP_Repeat schemes 1 and 2: Kruskal-Wallis, BH q < .05 and dual projection.
n = size(Y,1);
if nargin < 6, ires = []; end
if nargin < 5 || isempty(screen)
    screen = A;
elseif isempty(ires)
    error('SeeCAT:harmonize','Separate screening loadings require scheme 2 repeatability scores.');
end
[~,~,group] = unique(site(:));
counts = accumarray(group,1);
m = size(A,2);
if isempty(Y) || m == 0 || numel(group) ~= n || numel(counts) < 2 || any(counts < 2) || ...
        size(A,1) ~= n || ~isequal(size(screen),size(A)) || size(protected,1) ~= n || ...
        any(~isfinite(Y),'all') || any(~isfinite([A screen protected]),'all')
    error('SeeCAT:harmonize','ICA-DP2 needs finite aligned data and loadings, and two or more subjects per site.');
end
p = ones(1,m);
for j = 1:m
    % Midranks and the Kruskal-Wallis tie correction, including an all-tied column.
    [~,~,idx] = unique(screen(:,j));
    ties = accumarray(idx,1);
    if numel(ties) == 1, continue, end
    ranks = cumsum(ties) - (ties-1)/2;
    groupMeans = accumarray(group,ranks(idx),[],@mean);
    c = 1 - sum(ties.^3-ties)/(n^3-n);
    stat = 12*sum(counts.*(groupMeans-(n+1)/2).^2)/(n*(n+1)*c);
    p(j) = gammainc(stat/2,(numel(counts)-1)/2,'upper');
end
[sorted,order] = sort(p);
q = ones(1,m);
q(order) = min(1,cummin(sorted.*(m./(1:m)),'reverse'));
retain = q < 0.05;
cutoff = [];
scheme = 1;
if ~isempty(ires)
    if ~isnumeric(ires) || ~isreal(ires) || ~isvector(ires) || numel(ires) ~= m || m < 3 || any(~isfinite(ires))
        error('SeeCAT:harmonize','Scheme 2 needs at least three components and one finite repeatability score per component.');
    end
    scores = sort(ires);
    cutoff = scores(floor(m/3));
    retain = retain & ires(:)' >= cutoff;
    scheme = 2;
end
selected = find(retain);
A = double(A)-mean(double(A),1);
[H,removed] = seecat.harmonize.ica_project(Y,A,selected,protected);
info = struct('scheme',scheme,'alpha',0.05,'correction','fdr_bh','test','Kruskal-Wallis', ...
    'p_values',p,'adjusted_p_values',q,'repeatability',ires,'repeatability_cutoff',cutoff, ...
    'selected_components',selected,'removed_rank',removed);
end

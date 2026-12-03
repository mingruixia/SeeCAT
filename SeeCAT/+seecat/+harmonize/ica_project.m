function [H,removed] = ica_project(Y,L,selected,protected)
% Project out only the part of site loadings orthogonal to the protected design.
n = size(Y,1);
effects = L(:,selected);
keep = orth([ones(n,1), double(protected)]);
residual = effects - keep*(keep'*effects);
% Use the original loading scale to discard roundoff when a selected
% component lies entirely in the protected subspace.
[U,S,~] = svd(residual,'econ');
tol = max(size(L))*eps(max(norm(effects,'fro'),realmin));
basis = U(:,diag(S)>tol);
H = Y - basis*(basis'*Y);
removed = size(basis,2);
end

function tol = residual_tol(X,P)
% Backward error of the least-squares projection, relative to response norm.
% Use the pseudoinverse so redundant but estimable designs are supported.
tol = 8*eps*max(size(X))*max(1,norm(X,'fro')*norm(P,'fro'));
end

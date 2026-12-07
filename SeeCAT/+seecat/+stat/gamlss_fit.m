function [beta,deviance,status] = gamlss_fit(Y,D)
% Joint likelihood for independent normal or sinh-arcsinh responses.
% The four-parameter fit adds a unit quadratic penalty on each predictor's
% mean squared distance from the constant-scale Gaussian starting model.
% Status 1 = converged, 2 = no residual variation, 3 = optimization failed.
X = {D.X};
n = size(Y,1);
widths = cellfun(@(A) size(A,2),X);
ends = cumsum(widths);
p = ends(end);
blocks = arrayfun(@(i) (ends(i)-widths(i)+1):ends(i),1:numel(X),'UniformOutput',false);
beta = nan(p,size(Y,2));
deviance = nan(1,size(Y,2));
status = repmat(uint8(3),1,size(Y,2));
% Constant-scale Gaussian MLE has a closed form, including for spline means.
if numel(X)==2 && widths(2)==1
    for first = 1:2048:size(Y,2)
        cols = first:min(first+2047,size(Y,2));
        b = X{1}\Y(:,cols);
        rms = sqrt(mean((Y(:,cols)-X{1}*b).^2,1));
        ok = rms > sqrt(eps)*std(Y(:,cols),1,1) & std(Y(:,cols),1,1)>0;
        status(cols) = 2;
        status(cols(ok)) = 1;
        beta(:,cols(ok)) = [b(:,ok);log(rms(ok))];
        deviance(cols(ok)) = n*(1+log(2*pi)+2*log(rms(ok)));
    end
    return
end
shape = numel(X)==4;
if shape
    % Work in a basis of unit RMS and uncorrelated columns. Distances in
    % these coordinates equal RMS link-predictor distances on the sample.
    toOriginal = cell(size(X));
    for k = 1:numel(X)
        [Q,R] = qr(X{k},0);
        X{k} = sqrt(n)*Q;
        % Recover original coefficients via R*bOriginal = sqrt(n)*bQR.
        toOriginal{k} = R;
    end
    constant = mean(X{2},1)';
end
for j = 1:size(Y,2)
    y = Y(:,j);
    center = mean(y);
    scale = std(y,1);
    if scale==0
        status(j)=2;
        continue
    end
    y = (y-center)/scale;
    start = zeros(p,1);
    if shape
        start(blocks{1}) = X{1}'*y/n;
    else
        start(blocks{1}) = X{1}\y;
    end
    rms = sqrt(mean((y-X{1}*start(blocks{1})).^2));
    if rms <= sqrt(eps)
        status(j)=2;
        continue
    end
    if shape
        start(blocks{2}) = constant*log(rms);
        fun = @(b) penalizedObjective(b,y,X,blocks,start);
    else
        start(blocks{2}(1)) = log(rms);
        fun = @(b) objective(b,y,X,blocks);
    end
    [b,loss,ok] = minimize(fun,start,shape);
    if ok && shape
        % A flat likelihood ridge (e.g. extreme shape) can have a small score.
        % Require a locally identifiable minimum before publishing coefficients.
        J = zeros(p);
        for c = 1:p
            h = eps^(1/3)*max(1,abs(b(c)));
            bump = zeros(p,1); bump(c) = h;
            [~,plus] = fun(b+bump); [~,minus] = fun(b-bump);
            J(:,c) = (plus-minus)/(2*h);
        end
        J = (J+J')/2;
        ok = all(isfinite(J),'all');
        if ok
            [~,flag] = chol(J);
            ok = flag==0 && rcond(J)>1e-10;
        end
    end
    if ok
        if shape
            % Report the raw likelihood and the coefficients in input coding.
            loss = loss - sum((b-start).^2)/(2*n);
            for k = 1:numel(X)
                idx = blocks{k};
                b(idx) = toOriginal{k} \ (sqrt(n)*b(idx));
            end
        end
        b(blocks{1}) = scale*b(blocks{1});
        b(1) = center+b(1);
        b(blocks{2}(1)) = log(scale)+b(blocks{2}(1));
        beta(:,j) = b;
        deviance(j) = 2*n*(loss+log(scale));
        status(j) = 1;
    end
end
end

function [loss,g] = objective(b,y,X,blocks)
% Average negative log density and analytic gradient on link scales.
mu = X{1}*b(blocks{1});
ls = X{2}*b(blocks{2});
s = exp(ls);
z = (y-mu)./s;
if numel(X)==2
    ll = ls + 0.5*z.^2;
    scores = {-z./s, 1-z.^2};
else
    nu = X{3}*b(blocks{3});
    lt = X{4}*b(blocks{4});
    tail = exp(lt);
    u = asinh(z);
    a = tail.*u-nu;
    h = hypot(1,z);
    w = sinh(a);
    da = w.*cosh(a)-tanh(a);
    dz = da.*tail./h + (z./h)./h;
    ll = ls-lt+log(h)-log(cosh(a))+0.5*w.^2;
    scores = {-dz./s,1-z.*dz,-da,da.*tail.*u-1};
end
loss = mean(ll)+0.5*log(2*pi);
g = zeros(size(b));
for k = 1:numel(X)
    g(blocks{k}) = X{k}'*scores{k}/numel(y);
end
end

function [loss,g] = penalizedObjective(b,y,X,blocks,reference)
[loss,g] = objective(b,y,X,blocks);
offset = b-reference;
n = numel(y);
loss = loss + sum(offset.^2)/(2*n);
g = g + offset/n;
end

function [b,f,ok] = minimize(fun,b,fastUpdate)
% BFGS with an Armijo line search. Check stationarity on the mean log likelihood.
[f,g] = fun(b);
I = eye(numel(b));
H = I;
ok = false;
for iter = 1:200
    if ~isfinite(f) || any(~isfinite(g)), return, end
    if norm(g,inf) < 1e-6
        ok = true;
        return
    end
    step = -H*g;
    if ~all(isfinite(step)) || g'*step >= 0
        H = I;
        step = -g;
    end
    rate = 1;
    accepted = false;
    for backtrack = 1:40
        next = b+rate*step;
        [fnew,gnew] = fun(next);
        if isfinite(fnew) && all(isfinite(gnew)) && fnew <= f+1e-4*rate*(g'*step)
            accepted = true;
            break
        end
        rate = rate/2;
    end
    if ~accepted, return, end
    dx = next-b;
    dg = gnew-g;
    curvature = dx'*dg;
    if curvature > eps*norm(dx)*norm(dg)
        if fastUpdate
            Hd = H*dg;
            H = H + ((1+(dg'*Hd)/curvature)/curvature)*(dx*dx') ...
                - (Hd*dx'+dx*Hd')/curvature;
        else
            A = I-dx*dg'/curvature;
            H = A*H*A'+dx*dx'/curvature;
        end
    end
    b = next; f = fnew; g = gnew;
end
end

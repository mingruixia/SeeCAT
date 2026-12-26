function [beta,deviance,status,diagnostics] = gamlss_fit(Y,D,workers)
% Joint likelihood for independent normal or sinh-arcsinh responses.
% The four-parameter fit adds a unit quadratic penalty on each predictor's
% mean squared distance from the constant-scale Gaussian starting model.
% Status 1 = converged, 2 = degenerate/unbounded, 3 = unstable/failed.
if nargin < 3, workers = 0; end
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
% Tied fraction, minimum/maximum fitted sigma, best objective, spread, starts.
diagnostics = nan(6,size(Y,2));
if numel(X)==2 && widths(2)==1
    for first = 1:2048:size(Y,2)
        cols = first:min(first+2047,size(Y,2));
        b = X{1}\Y(:,cols);
        rms = sqrt(mean((Y(:,cols)-X{1}*b).^2,1));
        % A rounded mean can give identical floating-point values a nonzero SD.
        values = Y(:,cols);
        varies = any(values ~= values(1,:),1);
        ok = varies & rms > sqrt(eps)*std(values,1,1);
        sorted = sort(values,1);
        diagnostics(1,cols) = sum(diff(sorted,1,1)==0,1)/n;
        diagnostics(2:3,cols(ok)) = repmat(rms(ok),2,1);
        diagnostics(4:6,cols(ok)) = [n*log(rms(ok))+n/2*(1+log(2*pi));zeros(1,nnz(ok));ones(1,nnz(ok))];
        status(cols) = 2;
        status(cols(ok)) = 1;
        beta(:,cols(ok)) = [b(:,ok);log(rms(ok))];
        deviance(cols(ok)) = n*(1+log(2*pi)+2*log(rms(ok)));
    end
    return
end
shape = numel(X)==4;
constant = [];
toOriginal = {};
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
layers = {};
if ~shape
    % For a log-scale direction d with sum(d)>0, log(sigma)-t*d
    % makes the likelihood unbounded if every positive row fits exactly.
    Z = X{2};
    % Include reference levels even with several categorical scale terms.
    extra = zeros(n,0);
    if isfield(D,'encoding')
        first = 2;
        for j = 1:numel(D(2).encoding)
            e = D(2).encoding{j};
            if strcmp(e.Type,'factor')
                ncols = numel(e.Levels)-1;
                extra(:,end+1) = 1-sum(Z(:,first:first+ncols-1),2); %#ok<AGROW>
            else
                ncols = numel(e.Mean);
            end
            first = first+ncols;
        end
    end
    candidates = [Z extra];
    for k = 2:size(candidates,2)
        v = candidates(:,k);
        levels = unique(v);
        directions = v;
        if numel(levels)>2 && numel(levels)<=32
            directions = [v,Z*(Z\double(v==levels'))];
        end
        for d = directions
            for direction = [-1 1]
                z = direction*d;
                if max(z)-min(z)<=64*eps(max(abs(z))), continue, end
                cut = mean(z)-16*eps(max(abs(z)));
                idx = z>cut;
                if all(idx) || any(cellfun(@(L) isequal(L.idx,idx),layers)), continue, end
                L.idx = idx;
                L.P = pinv(X{1}(idx,:));
                layers{end+1} = L; %#ok<AGROW>
            end
        end
    end
end
parfor (j = 1:size(Y,2), workers)
    [beta(:,j),deviance(j),status(j),diagnostics(:,j)] = fitVoxel(Y(:,j),X,blocks,p,shape,constant,toOriginal,layers);
end
end

function [beta,deviance,status,diagnostics] = fitVoxel(y,X,blocks,p,shape,constant,toOriginal,layers)
beta = nan(p,1);
deviance = NaN;
status = uint8(3);
n = numel(y);
diagnostics = nan(6,1);
diagnostics(1) = 1-numel(unique(y))/n;
center = mean(y);
scale = std(y,1);
if scale==0 || all(y==y(1))
    status = uint8(2);
    return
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
    status = uint8(2);
    return
end
if shape
    start(blocks{2}) = constant*log(rms);
    fun = @(b) penalizedObjective(b,y,X,blocks,start);
else
    start(blocks{2}(1)) = log(rms);
    fun = @(b) objective(b,y,X,blocks);
end
starts = start;
if shape
    % Keep the penalty anchored to the same Gaussian reference for all starts.
    for a = [-1 -1; -0.5 0.5]
        b0 = start;
        b0(blocks{2}) = constant*(log(rms)+a(1));
        b0(blocks{3}) = mean(X{3},1)'*a(2);
        b0(blocks{4}) = mean(X{4},1)'*(-0.5);
        starts(:,end+1) = b0; %#ok<AGROW>
    end
    count = 0;
    if diagnostics(1)>0
        [m,count] = mode(y);
        b0 = zeros(p,1);
        b0(blocks{1}) = mean(X{1},1)'*m;
        b0(blocks{2}) = constant*(-9);
        b0(blocks{4}) = mean(X{4},1)'*(-2);
        if count>=max(3,n/5), starts(:,end+1) = b0; end
    end
else
    for i = 1:numel(layers)
        L = layers{i};
        mu = start(blocks{1});
        mu = mu + L.P*(y(L.idx)-X{1}(L.idx,:)*mu);
        r = y-X{1}*mu;
        if norm(r(L.idx))<=32*eps*n*max(1,norm(mu)*norm(X{1}(L.idx,:),'fro'))
            status = uint8(2);
            return
        end
        sd = zeros(n,1);
        sd(L.idx) = sqrt(mean(r(L.idx).^2));
        sd(~L.idx) = sqrt(mean(r(~L.idx).^2));
        starts(:,end+1) = [mu;X{2}\log(max(sd,eps))]; %#ok<AGROW>
    end
end
loss = Inf;
bestSeen = Inf;
worst = -Inf;
for i = 1:size(starts,2)
    [candidate,f,ok] = minimize(fun,starts(:,i),shape);
    if ~isfinite(f), continue, end
    bestSeen = min(bestSeen,f);
    if ok
        worst = max(worst,f);
        % Treat equal optima deterministically across equivalent response scales.
        if ~isfinite(loss) || f < loss-32*eps(max(1,abs(loss)))
            b = candidate;
            loss = f;
        end
    end
end
diagnostics(6) = size(starts,2);
if ~isfinite(loss), return, end
sigma = exp(X{2}*b(blocks{2}));
diagnostics(2:5) = [scale*min(sigma);scale*max(sigma);n*(loss+log(scale));n*(worst-bestSeen)];
if n*(loss-bestSeen)>1e-5 || min(sigma)<sqrt(eps) || max(sigma)>1/sqrt(eps)
    return
end
% Do not endorse a continuous reference distribution dominated by a point mass.
if shape && diagnostics(1)>0 && count>=max(3,n/3), return, end
% A flat likelihood ridge can have a small score, for either family.
J = zeros(p);
for c = 1:p
    h = eps^(1/3)*max(1,abs(b(c)));
    bump = zeros(p,1);
    bump(c) = h;
    [~,plus] = fun(b+bump);
    [~,minus] = fun(b-bump);
    J(:,c) = (plus-minus)/(2*h);
end
J = (J+J')/2;
if any(~isfinite(J),'all'), return, end
[~,flag] = chol(J);
if flag~=0 || rcond(J)<=1e-10, return, end
if shape
    % Refine an accepted stationary point. A tiny error in the penalized
    % objective can be first order in the separately reported raw deviance.
    [~,g] = fun(b);
    trial = b-J\g;
    [value,gradient] = fun(trial);
    if value<=loss+32*eps(max(1,abs(loss))) && norm(gradient,inf)<norm(g,inf) && ...
            norm(trial-b)<1e-4*max(1,norm(b))
        b = trial;
        loss = value;
        sigma = exp(X{2}*b(blocks{2}));
        diagnostics(2:4) = [scale*min(sigma);scale*max(sigma);n*(loss+log(scale))];
    end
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
beta = b;
deviance = 2*n*(loss+log(scale));
status = uint8(1);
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

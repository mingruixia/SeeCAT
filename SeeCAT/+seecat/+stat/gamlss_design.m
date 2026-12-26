function [D,columns] = gamlss_design(cfg,maps)
% Parse additive terms, or build one regression matrix per distribution parameter.
params = {'mu','sigma','nu','tau'};
if strcmp(cfg.gamlss_family,'normal')
    if ~isempty(cfg.gamlss_nu) || ~isempty(cfg.gamlss_tau)
        error('SeeCAT:stat','Skewness and tailweight terms require the sinh_arcsinh family.');
    end
    params = params(1:2);
end
D = struct('parameter',{},'X',{},'names',{},'encoding',{});
columns = {};
for k = 1:numel(params)
    terms = cfg.(['gamlss_' params{k}]);
    used = {};
    if nargin > 1
        X = ones(height(maps),1);
        names = {'intercept'};
        encoding = {};
    end
    for j = 1:numel(terms)
        term = strtrim(terms{j});
        spline = startsWith(term,'spline(') && endsWith(term,')');
        col = term;
        if spline, col = strtrim(term(8:end-1)); end
        if ~isvarname(col) || ismember(col,{'path','sub','level'}) || ismember(col,used)
            error('SeeCAT:stat','Invalid, reserved or repeated GAMLSS term "%s" for %s.',term,params{k});
        end
        used{end+1} = col; %#ok<AGROW>
        if nargin < 2, continue, end
        v = maps.(col);
        if ismember(col,cfg.gamlss_factors)
            v = cellstr(string(v));
        elseif ismember(col,cfg.gamlss_numeric) && ~(isnumeric(v) || islogical(v))
            error('SeeCAT:stat','Expected numeric values for %s.',col);
        end
        if isnumeric(v) || islogical(v)
            v = double(v(:));
            if any(~isfinite(v)) || numel(unique(v)) < 2
                error('SeeCAT:stat','GAMLSS predictor %s must vary and be finite.',col);
            end
            if spline
                [B,e] = seecat.harmonize.spline_basis(v,3);
                e.Type = 'natural_cubic';
                if size(B,2) ~= 3 || any(~isfinite(B),'all')
                    error('SeeCAT:stat','Predictor %s has insufficient distinct knots for a three-df spline.',col);
                end
                labels = strcat(term,{'[1]','[2]','[3]'});
            else
                B = (v-mean(v))/std(v);
                e = struct('Type','numeric','Mean',mean(v),'SD',std(v));
                labels = {col};
            end
        else
            if spline, error('SeeCAT:stat','Spline predictor %s must be numeric.',col); end
            [levels,~,idx] = unique(cellstr(string(v)));
            if numel(levels)<2, error('SeeCAT:stat','Factor %s has only one level.',col); end
            e = struct('Type','factor','Levels',{levels},'Reference',levels{1});
            B = double(idx==(2:numel(levels)));
            labels = strcat(col,'=',levels(2:end)');
        end
        e.Column = col;
        encoding{end+1} = e; %#ok<AGROW>
        X = [X B]; names = [names labels]; %#ok<AGROW>
    end
    columns = union(columns,used,'stable');
    if nargin > 1
        if rank(X) ~= size(X,2)
            error('SeeCAT:stat','The %s design is rank deficient. Remove redundant terms.',params{k});
        end
        D(k) = struct('parameter',params{k},'X',X,'names',{names},'encoding',{encoding});
    end
end
if nargin > 1 && sum(arrayfun(@(p) size(p.X,2),D)) >= height(maps)
    error('SeeCAT:stat','GAMLSS needs more independent observations than fitted coefficients.');
end
if ~isempty(intersect(cfg.gamlss_factors,cfg.gamlss_numeric)) || ...
        ~all(ismember([cfg.gamlss_factors(:);cfg.gamlss_numeric(:)],columns))
    error('SeeCAT:stat','Specify distinct factor and numeric columns used in the model.');
end
columns = reshape(columns,1,[]);
end

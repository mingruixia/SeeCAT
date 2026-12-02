function [D, maps] = degree(Y, xyz, opt)
% DEGREE  Voxel-wise degree (and strength) of the correlation network.
%   [D, maps] = seecat.conn.degree(Y, xyz, opt)
%
% Y is T x V (good frames only, one column per voxel of the mask), XYZ is
% 3 x V voxel coordinates in mm. OPT fields (defaults in brackets):
%   threshold        r threshold; values >= it count [0.2]
%   sign             cellstr of 'positive', 'absolute', 'negative' [{'positive'}]
%   weight           cellstr of 'binary' (degree), 'weighted' (strength)
%                    [{'binary', 'weighted'}]
%   exclude_local_mm connections shorter than this are ignored; 0 = off [0]
%   distance_edges   bin edges in mm, e.g. [0 75 Inf]; a connection of
%                    length d is in bin k when edges(k) < d <= edges(k+1)
%                    [[0 Inf]]
%   block            voxels per block of the correlation matrix [1000]
% D is V x K, one column per map; MAPS(k) has sign, weight, lo, hi.
%
% Same definition as SeeCAT 1.0's VoxDeg: r from z-scored series, sign
% applied (absolute: |r|; negative: -r, then < 0 set to 0), r < threshold
% set to 0, binary counts what is left, weighted sums it. The voxel itself
% is excluded by distance (d = 0 is in no bin). Voxels without variance
% have no connections. Off-diagonal blocks are evaluated once for both endpoints.
% Correlation and distance arrays are at most block x block.

opt = defaults(opt);
[T, V] = size(Y);
Z = double(Y) - mean(Y, 1);
sd = std(Z, 0, 1);
dead = ~(sd > 0) | any(~isfinite(Z), 1);
Z = Z ./ sd;
Z(:, dead) = 0;
Z = Z / sqrt(T - 1);                          % so that Z' * Z = r

maps = struct('sign', {}, 'weight', {}, 'lo', {}, 'hi', {});
for s = opt.sign
    for w = opt.weight
        for b = 1:numel(opt.distance_edges) - 1
            maps(end+1) = struct('sign', s{1}, 'weight', w{1}, ...
                'lo', opt.distance_edges(b), 'hi', opt.distance_edges(b + 1)); %#ok<AGROW>
        end
    end
end
D = zeros(V, numel(maps));
needDist = opt.exclude_local_mm > 0 || ~isequal(opt.distance_edges, [0 Inf]);
xyz = double(xyz);
signs = unique(opt.sign,'stable');
combineAbsolute = opt.threshold >= 0 && all(ismember({'positive','negative','absolute'},signs));
if combineAbsolute
    signs(strcmp(signs,'absolute')) = [];
end
nBins = numel(opt.distance_edges)-1;
% Select columns by their published map definitions, including duplicates.
mapColumns = cell(nBins,numel(signs));
for b = 1:nBins
    for si = 1:numel(signs)
        mapColumns{b,si} = find([maps.lo] == opt.distance_edges(b) & [maps.hi] == opt.distance_edges(b+1) & strcmp({maps.sign},signs{si}));
    end
end
for j0 = 1:opt.block:V
    j = j0:min(j0 + opt.block - 1, V);
    left = Z(:,j);
    for h0 = j0:opt.block:V
        h = h0:min(h0 + opt.block - 1, V);
        R = left' * Z(:,h);
        diagonal = h0 == j0;
        if diagonal
            R(1:numel(j)+1:end) = 0;
        end
        if needDist
            dist = sqrt((xyz(1,j)' - xyz(1,h)).^2 + ...
                        (xyz(2,j)' - xyz(2,h)).^2 + ...
                        (xyz(3,j)' - xyz(3,h)).^2);
        end
        for b = 1:nBins
            band = R;
            if needDist
                inside = dist > opt.distance_edges(b) & dist <= opt.distance_edges(b+1);
                if opt.exclude_local_mm > opt.distance_edges(b)
                    inside = inside & dist >= opt.exclude_local_mm;
                end
                band(~inside) = 0;
            end
            for si = 1:numel(signs)
                switch signs{si}
                    case 'positive'
                        S = band;
                    case 'absolute'
                        S = abs(band);
                    case 'negative'
                        S = -band;
                end
                S(S < opt.threshold) = 0;
                for k = mapColumns{b,si}
                    if strcmp(maps(k).weight, 'binary')
                        values = S > 0;
                    else
                        values = S;
                    end
                    D(j,k) = D(j,k) + sum(values,2,'double');
                    if ~diagonal
                        D(h,k) = D(h,k) + sum(values,1,'double')';
                    end
                end
            end
        end
    end
end
if combineAbsolute
    for k = find(strcmp({maps.sign},'absolute'))
        sameMap = strcmp({maps.weight},maps(k).weight) & [maps.lo] == maps(k).lo & [maps.hi] == maps(k).hi;
        pos = find(sameMap & strcmp({maps.sign},'positive'),1);
        neg = find(sameMap & strcmp({maps.sign},'negative'),1);
        D(:,k) = D(:,pos) + D(:,neg);
    end
end
D(dead, :) = 0;
end

function opt = defaults(opt)
d = struct('threshold', 0.2, 'sign', {{'positive'}}, 'weight', {{'binary', 'weighted'}}, ...
    'exclude_local_mm', 0, 'distance_edges', [0 Inf], 'block', 1000);
for f = fieldnames(d)'
    if ~isfield(opt, f{1}) || isempty(opt.(f{1}))
        opt.(f{1}) = d.(f{1});
    end
end
opt.sign = reshape(cellstr(opt.sign),1,[]);
opt.weight = reshape(cellstr(opt.weight),1,[]);
opt.distance_edges = opt.distance_edges(:)';
end

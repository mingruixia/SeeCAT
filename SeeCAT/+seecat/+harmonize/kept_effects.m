function [M, names] = kept_effects(maps, cfg)
M = zeros(height(maps), 0);
names = {};
for c = cfg.covariates(:)'
    v = maps.(c{1});
    if isnumeric(v) || islogical(v)
        M = [M, double(v)]; %#ok<AGROW>
        names{end+1} = c{1}; %#ok<AGROW>
    else
        v = string(v);
        lv = unique(v);
        for j = 2:numel(lv)
            M = [M, double(v == lv(j))]; %#ok<AGROW>
            names{end+1} = sprintf('%s_%s', c{1}, lv(j)); %#ok<AGROW>
        end
    end
end
for c = cfg.nonlinear(:)'
    B = seecat.harmonize.spline_basis(double(maps.(c{1})), cfg.spline_df);
    M = [M, B]; %#ok<AGROW>
    names = [names, arrayfun(@(j) sprintf('%s_ns%d', c{1}, j), 1:size(B, 2), 'UniformOutput', false)]; %#ok<AGROW>
end
end

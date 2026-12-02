function app = view_analysis(R,k)
% VIEW_ANALYSIS  Open the selected Analyze result on the input voxel grid.
% 1:5 before F, 6:10 after F, 11:13 before/after/change in partial eta squared.
folder = tempname;
mkdir(folder);
cleanup = onCleanup(@() rmdir(folder,'s'));
model = seecat.view.Model();
maps = k;
if isfield(R,'after')
    if k <= 10
        threshold = mod(k-1,5)+1;
        maps = unique([k threshold threshold+5 13],'stable');
    else
        maps = unique([k 11 12 13],'stable');
    end
end
labels = cell(size(maps));
for j = 1:numel(maps)
    [file,label,direction] = makeImage(folder,R,maps(j));
    idx = model.addLayer(file);
    labels{j} = label;
    model.setThreshold(idx,struct('mode','stat','value',0,'sign',direction));
end
if numel(maps) > 1
    layers = struct('file',{model.layers.file},'label',labels);
    app = seecat.view.window(model,layers);
else
    app = seecat.view.window(model);
    app.fig.Name = ['SeeCAT Viewer - Site effect - ' labels{1}];
end
setappdata(app.fig,'AnalyzeImageCleanup',cleanup);
end

function [file,label,direction] = makeImage(folder,R,k)
tags = {'unc05','unc01','unc001','voxelFDR','voxelFWE'};
name = fullfile(folder,sprintf('layer%d',k));
if ~isempty(R.space), name = [name '_space-' R.space]; end
vol = zeros(R.hdr.dim,'single');
direction = 'pos';
if k <= 10
    label = '';
    stage = R;
    if isfield(R,'after')
        label = 'Before - ';
        if k > 5
            k = k - 5;
            stage = R.after;
            label = 'After - ';
        end
    end
    selected = stage.keep(:,k);
    vol(R.index(selected)) = stage.F(selected);
    label = [label stage.labels{k}];
    suffix = ['_desc-site' tags{k} '_stat-F'];
else
    switch k
        case 11
            values = R.eta2; label = 'Before - partial eta squared';
        case 12
            values = R.after.eta2; label = 'After - partial eta squared';
        case 13
            values = R.delta_eta2; label = 'Change in partial eta squared (after - before)';
            direction = 'both';
    end
    vol(R.index) = values;
    suffix = '_desc-siteEffect_map';
end
file = [name suffix '.nii'];
seecat.io.write_nii(vol,R.hdr,file,'Descrip',label);
end

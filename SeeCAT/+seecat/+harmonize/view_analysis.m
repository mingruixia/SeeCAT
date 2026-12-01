function app = view_analysis(R,k)
% VIEW_ANALYSIS  Open the selected Analyze result on the input voxel grid.
tags = {'unc05','unc01','unc001','voxelFDR','voxelFWE'};
name = tempname;
if ~isempty(R.space), name = [name '_space-' R.space]; end
file = [name '_desc-site' tags{k} '_stat-F.nii'];
cleanup = onCleanup(@() removeImage(file));
vol = zeros(R.hdr.dim,'single');
selected = R.keep(:,k);
vol(R.index(selected)) = R.F(selected);
seecat.io.write_nii(vol,R.hdr,file,'Descrip',R.labels{k});
model = seecat.view.Model();
idx = model.addLayer(file);
% The map has already been thresholded by Analyze. Show every retained voxel.
model.setThreshold(idx,struct('mode','stat','value',0,'sign','pos'));
app = seecat.view.window(model);
app.fig.Name = ['SeeCAT Viewer - Site effect - ' R.labels{k}];
setappdata(app.fig,'AnalyzeImageCleanup',cleanup);
end

function removeImage(file)
if isfile(file), delete(file); end
end

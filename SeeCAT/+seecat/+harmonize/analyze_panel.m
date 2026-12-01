function [panel,reset] = analyze_panel(parent,readConfig,T)
% ANALYZE_PANEL  Site differences in the selected input maps, before harmonisation.
panel = uigridlayout(parent,[3 1],'RowHeight',{32,44,'1x'},'Padding',[0 0 0 0], ...
    'RowSpacing',5,'BackgroundColor',T.panel);
bar = uigridlayout(panel,[1 3],'ColumnWidth',{85,'1x',80},'Padding',[0 0 0 0], ...
    'ColumnSpacing',6,'BackgroundColor',T.panel);
analyze = uibutton(bar,'Text','Analyze','ButtonPushedFcn',@runAnalysis);
choice = uidropdown(bar,'Items',{'Voxel threshold'},'Enable','off');
viewer = uibutton(bar,'Text','Viewer','Enable','off','ButtonPushedFcn',@openViewer);
initial = 'Select one NIfTI map per participant. Tests Site as a factor, adjusted for the selected covariates.';
status = uilabel(panel,'Text',initial,'WordWrap','on','FontColor',T.text2);
counts = uitable(panel,'ColumnName',{'Voxel threshold','Significant voxels'}, ...
    'ColumnWidth',{'auto',125},'RowName',{},'ColumnEditable',[false false],'Data',cell(0,2));
result = [];
previous = [];
reset = @invalidate;
    function invalidate()
        if isempty(previous), return, end
        result = [];
        previous = [];
        counts.Data = cell(0,2);
        choice.Enable = 'off';
        viewer.Enable = 'off';
        status.Text = 'Inputs changed. Click Analyze to update the site test.';
    end
    function runAnalysis(~,~)
        invalidate();
        fig = ancestor(panel,'figure');
        if strcmp(fig.Visible,'on')
            progress = uiprogressdlg(fig,'Title','Analyze site effects','Indeterminate','on', ...
                'Message','Reading input maps and fitting the voxelwise site test...');
            closeOnReturn = onCleanup(@() close(progress));
        end
        try
            snapshot = readConfig();
            R = seecat.harmonize.analyze(snapshot);
            choice.Items = R.labels;
            choice.Value = R.labels{4};
            counts.Data = [R.labels(:),num2cell(R.counts(:))];
            siteSizes = compose('%s (n=%d)',string(R.sites),R.site_counts);
            status.Text = sprintf('%s | F(%d,%d) | %d tested voxels | %d dropped entries', ...
                strjoin(siteSizes,', '),R.df,R.n_tested,numel(R.dropped));
            status.Tooltip = strjoin([R.covariates(:);R.dropped(:)],newline);
            result = R;
            previous = snapshot;
            choice.Enable = 'on';
            viewer.Enable = 'on';
        catch err
            status.Text = err.message;
            status.Tooltip = err.message;
        end
    end
    function openViewer(~,~)
        try
            if ~isequaln(previous,readConfig())
                invalidate(); return
            end
            k = find(strcmp(result.labels,choice.Value),1);
            seecat.harmonize.view_analysis(result,k);
        catch err
            uialert(ancestor(panel,'figure'),err.message,'Site effect Viewer');
        end
    end
end

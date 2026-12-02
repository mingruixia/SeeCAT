function [panel,reset,panelHeight] = analyze_panel(parent,readConfig,T)
% ANALYZE_PANEL  Site differences in the input maps and completed harmonization outputs.
panel = uigridlayout(parent,[4 1],'RowHeight',{32,32,74,156},'Padding',[0 0 0 0], ...
    'RowSpacing',5,'BackgroundColor',T.panel);
panelHeight = sum([panel.RowHeight{:}]) + 3*panel.RowSpacing;
actions = uigridlayout(panel,[1 2],'ColumnWidth',{85,150},'Padding',[0 0 0 0],'BackgroundColor',T.panel);
uibutton(actions,'Text','Analyze','ButtonPushedFcn',@(~,~) runAnalysis(false));
uibutton(actions,'Text','Compare before / after','ButtonPushedFcn',@(~,~) runAnalysis(true));
bar = uigridlayout(panel,[1 2],'ColumnWidth',{'1x',80},'Padding',[0 0 0 0], ...
    'ColumnSpacing',6,'BackgroundColor',T.panel);
choice = uidropdown(bar,'Items',{'Voxel threshold'},'Enable','off');
viewer = uibutton(bar,'Text','Viewer','Enable','off','ButtonPushedFcn',@openViewer);
initial = 'Select one NIfTI map per participant. Tests Site as a factor, adjusted for the selected covariates.';
status = uilabel(panel,'Text',initial,'WordWrap','on','FontColor',T.text2);
counts = uitable(panel,'ColumnName',{'Voxel threshold','Significant voxels'}, ...
    'ColumnWidth',{'auto',125},'RowName',{},'Data',cell(0,2));
result = [];
previous = [];
reset = @invalidate;
    function invalidate()
        if isempty(previous), return, end
        result = [];
        previous = [];
        counts.Data = {};
        choice.Enable = 'off';
        viewer.Enable = 'off';
        status.Text = 'Inputs changed. Click Analyze to update the site test.';
    end
    function runAnalysis(compare)
        invalidate();
        fig = ancestor(panel,'figure');
        if strcmp(fig.Visible,'on')
            progress = uiprogressdlg(fig,'Title','Analyze site effects','Indeterminate','on', ...
                'Message','Reading input maps and fitting the voxelwise site test...');
            closeOnReturn = onCleanup(@() close(progress));
        end
        try
            snapshot = readConfig(compare);
            R = seecat.harmonize.analyze(snapshot,compare);
            if compare
                choice.Items = cellstr(["Before - " + string(R.labels),"After - " + string(R.after.labels), ...
                    "Before - partial eta squared","After - partial eta squared","Change in partial eta squared (after - before)"]);
                choice.Value = choice.Items{end};
                counts.ColumnName = {'Voxel threshold','Before','After'};
                counts.ColumnWidth = {'auto',65,65};
                counts.Data = [R.labels(:),num2cell(R.counts(:)),num2cell(R.after.counts(:))];
            else
                choice.Items = R.labels;
                choice.Value = R.labels{4};
                counts.ColumnName = {'Voxel threshold','Significant voxels'};
                counts.ColumnWidth = {'auto',125};
                counts.Data = [R.labels(:),num2cell(R.counts(:))];
            end
            siteSizes = compose('%s (n=%d)',string(R.sites),R.site_counts);
            status.Text = sprintf('%s | F(%d,%d) | %d tested voxels | %d dropped entries', ...
                strjoin(siteSizes,', '),R.df,R.n_tested,numel(R.dropped));
            if compare
                status.Text = sprintf('After counts are descriptive. %s | Mean partial η²: %.3g before, %.3g after (change %+.3g)', ...
                    status.Text,mean(R.eta2),mean(R.after.eta2),mean(R.delta_eta2));
            end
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
            if ~isequaln(previous,readConfig(isfield(result,'after')))
                invalidate(); return
            end
            k = find(strcmp(choice.Items,choice.Value),1);
            seecat.harmonize.view_analysis(result,k);
        catch err
            uialert(ancestor(panel,'figure'),err.message,'Site effect Viewer');
        end
    end
end

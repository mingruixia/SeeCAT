function app = launcher()
% LAUNCHER  The SeeCAT main window (design gui.md, section 2).
%   seecat.gui.launcher        % or simply: SeeCAT
%
% Side bar with the pipelines; for the selected one a header with section
% links, its form (from seecat.<p>.gui) as cards in one scrolling column, a
% right-hand column with help on the option being edited and the run
% status, and a log drawer at the bottom. Run starts the pipeline in a
% separate MATLAB process (seecat.gui.runner) and follows its log.

T = seecat.gui.theme();
pages = struct( ...
    'name', {'Import to BIDS', 'Preprocessing', 'fMRIPrep denoising', 'Seed FC', 'Degree', 'Gradients', ...
    'Harmonize', 'Statistics', 'Viewer', 'Data check', 'QC reports'}, ...
    'pipe', {'', 'prep', 'fmriprep', 'fc', 'degree', 'gradient', 'harmonize', 'stat', '', '', ''}, ...
    'icon', {'dicom', 'sliders', 'filter', 'target', 'network', 'gradient', 'merge', 'stat', 'brain', 'activity', 'report'}, ...
    'group', {'PREPARE', 'PREPARE', 'PREPARE', 'ANALYSE', 'ANALYSE', 'ANALYSE', 'ANALYSE', 'ANALYSE', ...
    'RESULTS', 'RESULTS', 'RESULTS'}, ...
    'summary', {'Put DICOM or NIfTI folders into a BIDS dataset: preview the names, correct them, convert.', ...
    'Slice timing, realignment, normalisation, denoising and smoothing of a raw BIDS dataset.', ...
    'Denoising and smoothing of fMRIPrep outputs, with the same steps as Preprocessing.', ...
    'Seed-based functional connectivity maps from denoised data.', ...
    'Voxel-wise degree centrality maps from denoised data.', ...
    'Connectivity gradients (diffusion map embedding), aligned across runs.', ...
    'Remove site and scanner effects from per-subject maps (ComBat and related models).', ...
    'Group GLM: t tests, ANOVA and regression, with RFT, FDR or TFCE correction.', ...
    'Slices, thresholds, clusters and surfaces of statistic maps.', ...
    'Volumes, TR and head motion of every BOLD run; open a run to step through its volumes.', ...
    'Confirm or change which runs are excluded, from motion, coverage and image quality metrics.'}, ...
    'about', {['Put DICOM folders (converted with dcm2niix) or NIfTI images (scanner or platform ' ...
    'exports with .json sidecars, or older .nii/.img data) into a BIDS dataset. The kind is ' ...
    'found from the files; subjects and sessions from the folders in any common layout. ' ...
    'Preview names lists every image with its BIDS name: T1w, BOLD (task from the series ' ...
    'name), field maps with IntendedFor and single-band references are recognised, localizers ' ...
    'left out. Edit a name in the Summary table (empty: leave it out), Convert, and Save as ' ...
    'rules to name the next subjects the same way.'], ...
    ['Preprocess a raw BIDS dataset with SPM: dummy-scan removal, slice timing, realignment, ' ...
    'normalisation to MNI (via T1w segmentation), nuisance regression with band-pass ' ...
    'filtering and high-motion censoring, and smoothing. Writes desc-denoised (for Seed FC and ' ...
    'Degree), desc-denoisedSm6, the confounds table and an HTML QC report per run.'], ...
    ['Denoise data already preprocessed by fMRIPrep, with the same regression, filtering, ' ...
    'censoring and smoothing as the Preprocessing page, so results from both are comparable. ' ...
    'Outputs use the same names and feed Seed FC, Degree, Gradients and Statistics.'], ...
    ['Seed-based functional connectivity: for every run and seed (a sphere or a mask), the ' ...
    'correlation of the seed''s mean signal with every voxel, as r and Fisher z maps. ' ...
    'Censored frames are left out. Use the z maps in Statistics.'], ...
    ['Voxel-wise degree centrality: every voxel of the mask is a node of a correlation network; ' ...
    'degree counts its connections above the r threshold and strength sums them. Maps are ' ...
    'written raw and z-scored, and smoothed afterwards if asked. Memory and time grow with ' ...
    'the square of the voxel count.'], ...
    ['Connectivity gradients (Margulies et al. 2016): the main axes along which connectivity ' ...
    'patterns change, e.g. from sensory to default-mode cortex. Per run, the connectivity ' ...
    'between nodes (voxels of a coarser grid, or atlas parcels) is embedded with diffusion ' ...
    'maps as in BrainSpace; the runs are then aligned so that gradient 1 means the same in ' ...
    'all of them. Writes one map per gradient and run (desc-grad1..., for Harmonize or ' ...
    'Statistics) and the group reference. Memory grows with the square of the node count.'], ...
    ['Multi-site harmonisation, between computing maps and the group statistics: removes ' ...
    'differences between sites or scanners from per-subject maps while keeping the effects ' ...
    'of interest (group, age, sex). Models: ComBat (parametric or non-parametric empirical ' ...
    'Bayes, without EB, location only), ComBat-GAM for nonlinear covariates, CovBat for ' ...
    'covariance, and plain linear regression; optionally onto a reference site. Writes the ' ...
    'maps with desc-<name>ComBat (or your label) for Statistics, and reports how many voxels ' ...
    'show a site effect before and after. For structural PNG slices, select DeRed to train ' ...
    'on matched images from two sites or apply a saved model for that site pair.'], ...
    ['Group statistics on the per-subject maps: one- and two-sample t tests, paired tests, ' ...
    'one-way and repeated-measures ANOVA, regression or your own design, with covariates. ' ...
    'Correction by random field theory (cluster or voxel FWE, as SPM), FDR, or TFCE with ' ...
    'permutations (as FSL randomise). Writes T/F, Z, p and effect maps, thresholded maps and ' ...
    'cluster tables; open them in the Viewer for atlas labels.'], ...
    ['Look at any NIfTI map on an MNI brain: three views, a single large view or a mosaic; ' ...
    'thresholds by value or p (with FWE or FDR for SeeCAT statistic maps), cluster tables ' ...
    'with atlas labels, surfaces, and saving the image or the thresholded map. 4D series can ' ...
    'be stepped through with their head motion.'], ...
    ['Check the data: for every BOLD run of a BIDS dataset or a derivatives folder, the ' ...
    'volumes, TR and, where a confounds table exists, head motion (mean and maximum FD, flagged ' ...
    'frames). Runs with high motion are highlighted. Open a run to step through its volumes.'], ...
    ['Decide which runs (and T1w images) take part in the analyses. After Preprocessing or ' ...
    'fMRIPrep denoising, the group QC report suggests exclusions by rules (largest translation and ' ...
    'rotation, mean FD, too little data, brain coverage) and warns about image quality outliers ' ...
    '(MRIQC metrics within each site). Here you see every run with these numbers, tick or untick ' ...
    'Exclude, add a note and save; Seed FC, Degree, Gradients, Harmonize and Statistics then leave ' ...
    'the excluded runs out. The HTML reports: one per run (registration, ' ...
    'tissue masks, carpet plot, tSNR, motion and censoring) and a group page that lists every run, so outliers are ' ...
    'easy to spot. Reports open in your web browser.']});
here = fileparts(fileparts(fileparts(mfilename('fullpath'))));   % SeeCAT/

scr = seecat.gui.matlab_screen();              % centred on MATLAB's screen
sz = min([1280 820], scr(3:4) - [40 80]);
fig = uifigure('Name', 'SeeCAT', 'Position', [round(scr(1:2) + (scr(3:4) - sz) / 2), sz], ...
    'Color', T.border, ...
    'Icon', fullfile(here, 'resources', 'logo_64.png'));
root = uigridlayout(fig, [1 2], 'ColumnWidth', {212, '1x'}, 'Padding', [0 0 0 0], ...
    'ColumnSpacing', 1, 'BackgroundColor', T.border);
nav = uihtml(root, 'HTMLSource', fullfile(here, 'resources', 'ui', 'nav.html'), ...
    'Data', navData('Preprocessing'), 'DataChangedFcn', @(s, ~) onNav(s.Data));
main = uigridlayout(root, [3 1], 'RowHeight', {98, '1x', 31}, 'Padding', [0 0 0 0], ...
    'RowSpacing', 1, 'BackgroundColor', T.border);

% ---- header ----
head = uigridlayout(main, [3 4], 'ColumnWidth', {'1x', 170, 86, 86}, 'RowHeight', {26, 18, '1x'}, ...
    'Padding', [22 0 16 14], 'RowSpacing', 2, 'ColumnSpacing', 8, 'BackgroundColor', T.panel);
title_ = uilabel(head, 'Text', '', 'FontSize', T.size.title, 'FontWeight', 'bold', 'FontColor', T.text);
title_.Layout.Column = [1 2];
loadB = button(head, 'Load', 'folder', @(~, ~) onLoad());
saveB = button(head, 'Save', 'save', @(~, ~) onSave());
desc = uilabel(head, 'Text', '', 'FontColor', T.text2);
desc.Layout.Row = 2;
desc.Layout.Column = [1 4];
tabs = uihtml(head, 'HTMLSource', fullfile(here, 'resources', 'ui', 'tabs.html'), ...
    'DataChangedFcn', @(s, ~) onTab(s.Data));
tabs.Layout.Row = 3;
tabs.Layout.Column = 1;
adv = uicheckbox(head, 'Text', 'Show advanced options', 'FontColor', T.text2, ...
    'ValueChangedFcn', @(~, ~) rebuild());
adv.Layout.Row = 3;
adv.Layout.Column = [2 4];

% ---- body: form | help and run ----
body = uigridlayout(main, [1 2], 'ColumnWidth', {'1x', 292}, 'Padding', [0 0 0 0], ...
    'ColumnSpacing', 1, 'BackgroundColor', T.border);
host = uipanel(body, 'BorderType', 'none', 'BackgroundColor', T.page);
side = uigridlayout(body, [12 1], 'RowHeight', {16, 36, '1x', 40, 1, 16, 22, 8, 18, 34, 30, 4}, ...
    'Padding', [18 14 18 16], 'RowSpacing', 6, 'BackgroundColor', T.side);
caption(side, 'OPTION');
helpTitle = uilabel(side, 'Text', '', 'FontWeight', 'bold', 'FontColor', T.text, 'WordWrap', 'on', ...
    'VerticalAlignment', 'top');
helpText = uitextarea(side, 'Value', '', 'Editable', 'off', 'FontColor', T.text2, ...   % scrolls when long
    'BackgroundColor', T.side, 'WordWrap', 'on');
helpMeta = uilabel(side, 'Text', '', 'FontColor', T.icon, 'WordWrap', 'on', 'VerticalAlignment', 'top', ...
    'FontSize', T.size.small);
uipanel(side, 'BorderType', 'none', 'BackgroundColor', T.border);
runCap = caption(side, 'RUN');
sg = uigridlayout(side, [1 3], 'ColumnWidth', {12, '1x', 60}, 'Padding', [0 0 0 0], 'ColumnSpacing', 6, ...
    'BackgroundColor', T.side);
lamp = uilamp(sg, 'Color', T.control);
statusL = uilabel(sg, 'Text', 'Ready', 'FontColor', T.text);
clockL = uilabel(sg, 'Text', '', 'FontColor', T.muted, 'HorizontalAlignment', 'right');
bar = uigridlayout(side, [1 2], 'ColumnWidth', {0, '1x'}, 'Padding', [0 0 0 0], 'ColumnSpacing', 0, ...
    'BackgroundColor', T.border);
uipanel(bar, 'BorderType', 'none', 'BackgroundColor', T.accent);
uipanel(bar, 'BorderType', 'none', 'BackgroundColor', T.border);
countL = uilabel(side, 'Text', '', 'FontColor', T.muted, 'FontSize', T.size.small);
rg = uigridlayout(side, [1 2], 'ColumnWidth', {'1x', 84}, 'Padding', [0 0 0 0], 'ColumnSpacing', 8, ...
    'BackgroundColor', T.side);
runB = uibutton(rg, 'Text', 'Run', 'Icon', seecat.gui.icon('play', '#FFFFFF'), 'FontWeight', 'bold', ...
    'BackgroundColor', T.accent, 'FontColor', [1 1 1], 'ButtonPushedFcn', @(~, ~) onRun());
stopB = button(rg, 'Stop', 'stop', @(~, ~) onStop());
stopB.Enable = 'off';
qcB = button(side, 'Open QC report', 'external', []);
qcB.Visible = 'off';
runParts = {runCap, sg, bar, countL, rg, qcB};

% ---- drawer: log | summary ----
drawer = uigridlayout(main, [2 1], 'RowHeight', {30, '1x'}, 'Padding', [0 0 0 0], 'RowSpacing', 0, ...
    'BackgroundColor', T.panel);
dh = uigridlayout(drawer, [1 6], 'ColumnWidth', {30, 64, 84, '1x', 30, 6}, 'Padding', [8 3 4 3], ...
    'ColumnSpacing', 4, 'BackgroundColor', T.panel);
fold = uibutton(dh, 'Text', '', 'Icon', seecat.gui.icon('chevron-up'), 'BackgroundColor', T.panel, ...
    'Tooltip', 'Show or hide the log', 'ButtonPushedFcn', @(~, ~) toggleDrawer());
logTab = uibutton(dh, 'Text', 'Log', 'ButtonPushedFcn', @(~, ~) showPane('log'));
sumTab = uibutton(dh, 'Text', 'Summary', 'ButtonPushedFcn', @(~, ~) showPane('summary'));
uilabel(dh, 'Text', '');
uibutton(dh, 'Text', '', 'Icon', seecat.gui.icon('copy'), 'BackgroundColor', T.panel, ...
    'Tooltip', 'Copy the log', 'ButtonPushedFcn', @(~, ~) copyLog());
pane = uigridlayout(drawer, [1 1], 'Padding', [0 0 0 0], 'BackgroundColor', T.logBg);
logBox = uitextarea(pane, 'FontName', T.mono, 'FontSize', T.size.small, ...   % editable: R2020b greys out read-only text areas
    'BackgroundColor', T.logBg, 'FontColor', T.logText, 'Value', {''});
summary = uitable(pane, 'Visible', 'off', 'RowName', {});
summary.Layout.Row = 1;
summary.Layout.Column = 1;

seecat.gui.segment([logTab, sumTab], [true false]);
state = struct('page', 'Preprocessing', 'pipe', '', 'cfg', [], 'defaults', [], 'form', [], 'drafts', struct(), ...
    'run', [], 'timer', [], 'help', '', 'started', [], 'units', 0, 'stale', 0, 'output', '', 'plan', []);
seecat.gui.style(fig);
app.fig = fig;
app.select = @(name) select(name);
app.config = @() currentConfig();
app.scrollTo = @(name) onTab(struct('clicked', name));
app.load = @loadFile;                             % for scripts and tests
app.run = @onRun;
show();

    % ---- navigation ------------------------------------------------------
    function d = navData(selected)
        groups = unique({pages.group}, 'stable');
        g = cell(1, numel(groups));
        for i = 1:numel(groups)
            k = find(strcmp({pages.group}, groups{i}));
            its = arrayfun(@(p) struct('id', p.name, 'label', p.name, ...
                'icon', seecat.gui.icon(p.icon, T.hex.icon, 'markup'), ...
                'iconOn', seecat.gui.icon(p.icon, T.hex.accent, 'markup')), pages(k), 'UniformOutput', false);
            g{i} = struct('title', groups{i}, 'items', {its});
        end
        foot = {struct('id', 'manual', 'label', 'Manual', 'icon', seecat.gui.icon('book', T.hex.icon, 'markup')), ...
            struct('id', 'about', 'label', 'About', 'icon', seecat.gui.icon('info', T.hex.icon, 'markup'))};
        d = struct('logo', seecat.gui.icon('logo', '', 'markup'), 'version', ['version ' seecat.version()], ...
            'font', T.font, 'selected', selected, 'groups', {g}, 'footer', {foot});
    end

    function onNav(d)
        if ~isfield(d, 'clicked'), return, end
        switch d.clicked
            case 'manual'
                openManual();
            case 'about'
                uialert(fig, sprintf(['SeeCAT %s\nBrain functional connectivity analysis\n\n' ...
                    'Mingrui Xia, Beijing Normal University\nLicence: GPL-3.0-or-later'], seecat.version()), ...
                    'About SeeCAT', 'Icon', fullfile(here, 'resources', 'logo_64.png'));
            otherwise
                if ~strcmp(d.clicked, state.page)
                    state.page = d.clicked;
                    show();
                end
        end
    end

    function select(name)
        state.page = name;
        nav.Data = navData(name);
        show();
    end

    function show()
        p = pages(strcmp({pages.name}, state.page));
        title_.Text = p.name;
        desc.Text = p.summary;
        if ~isempty(state.pipe) && ~isempty(state.form)   % keep what the page held, for coming back
            try
                state.drafts.(state.pipe) = state.form.draft(state.cfg);
            catch                                   % an invalid entry: keep the last good settings
                state.drafts.(state.pipe) = state.cfg;
            end
        end
        state.form = [];                          % its controls are deleted below
        delete(host.Children);
        host.SizeChangedFcn = '';                 % set again by seecat.gui.form
        host.Scrollable = 'off';
        state.pipe = p.pipe;
        setHelp('', '', '');
        isPipe = ~isempty(p.pipe);
        for h = [loadB, saveB, adv]
            h.Visible = onOff(isPipe);
        end
        for k = 1:numel(runParts)
            if k < numel(runParts) || ~isPipe
                runParts{k}.Visible = onOff(isPipe);
            end
        end
        if isPipe
            state.defaults = seecat.config(p.pipe);
            state.cfg = state.defaults;
            if isfield(state.drafts, p.pipe)      % settings left on this page earlier in the session
                state.cfg = state.drafts.(p.pipe);
            elseif strcmp(p.pipe,'harmonize')
                % Start interactive DeRed users at paired training. Saved configurations
                % retain their workflow, including the original public-weights example.
                state.cfg.dered_mode = 'train';
            end
            rebuild();
            return
        end
        tabs.Data = struct('font', T.font, 'sections', {{}}, 'active', '');
        switch p.name
            case 'Import to BIDS'
                importPage();
            case 'Viewer'
                viewerPage();
            case 'Data check'
                dataPage();
            case 'QC reports'
                qcPage();
        end
    end

    function rebuild()
        if isempty(state.pipe), return, end
        if ~isempty(state.form)
            try
                state.cfg = state.form.draft(state.cfg);
            catch
            end
        end
        delete(host.Children);
        state.form = seecat.gui.form(host, feval(['seecat.' state.pipe '.gui']), state.cfg, adv.Value, @onHelp, @updateTabs);
        updateTabs(state.form.sections);
        seecat.gui.style(host);
        drawnow;                                  % let the window settle, then fit the cards
        state.form.fit();
    end

    function updateTabs(secs)
        tabs.Data = struct('font', T.font, 'sections', {secs}, 'active', secs{1});
    end

    function onTab(d)
        if isfield(d, 'clicked') && ~isempty(state.form)
            state.form.scrollTo(d.clicked);
        end
    end

    % ---- help column -------------------------------------------------------
    function onHelp(f)
        if strcmp(state.help, f.path), return, end
        state.help = f.path;
        txt = f.help;
        if isempty(txt)
            txt = 'No further description; see the manual.';
        end
        dv = getPath(state.defaults, f.path);
        if islogical(dv) && isscalar(dv)          % a tick box: on/off, not 1/0
            def = char(string(onOff(dv)));
        else
            def = seecat.gui.format(dv, f.widget);
        end
        if isempty(def)
            def = '(empty)';
        end
        setHelp(f.label, txt, sprintf('Default:  %s\nBatch:  %s', def, f.path));
    end

    function setHelp(t, txt, meta)
        if isempty(t)
            state.help = '';
            p = pages(strcmp({pages.name}, state.page));
            t = p.name;
            txt = [p.about ' Click the info icon of an option, or edit it, to see its description here.'];
            if isempty(p.pipe) && ~strcmp(p.name, 'Import to BIDS')
                txt = p.about;
            end
            meta = '';
        end
        helpTitle.Text = t;
        helpText.Value = strsplit(txt, newline, 'CollapseDelimiters', false);   % keep blank lines between paragraphs
        scroll(helpText, 'top');
        helpMeta.Text = meta;
    end

    % ---- config files ------------------------------------------------------
    function cfg = currentConfig()
        if isempty(state.form)
            error('SeeCAT:gui', 'Select a pipeline first.');
        end
        cfg = state.form.get(state.cfg);
    end

    function onLoad()
        [f, p] = uigetfile('*.json', 'Load a SeeCAT config');
        figure(fig);
        if isequal(f, 0), return, end
        loadFile(fullfile(p, f));
    end

    function loadFile(file)
        cfg = seecat.config(file);
        if strcmp(cfg.pipeline,'stat') && strcmp(cfg.design,'gamlss')
            % A saved GAMLSS configuration has no GLM inference selection.
            defaults = seecat.stat.defaults();
            cfg.inference = defaults.inference;
        end
        k = find(strcmp({pages.pipe}, cfg.pipeline), 1);
        select(pages(k).name);
        state.cfg = cfg;
        state.form = [];
        rebuild();
    end

    function onSave()
        [f, p] = uiputfile('*.json', 'Save the config', [state.pipe '_config.json']);
        figure(fig);
        if isequal(f, 0), return, end
        try
            seecat.save_config(currentConfig(), fullfile(p, f));
        catch err
            uialert(fig, err.message, 'Save config');
        end
    end

    % ---- running -----------------------------------------------------------
    function onRun()
        try
            cfg = currentConfig();
            seecat.check_config(seecat.config(cfg));
        catch err
            uialert(fig, err.message, 'Check the options');
            return
        end
        logBox.Value = {sprintf('Starting %s in a new MATLAB process ...', state.pipe)};
        summary.Data = table();
        openDrawer(true);
        showPane('log');
        qcB.Visible = 'off';
        state.run = seecat.gui.runner(cfg);
        state.started = tic;
        state.units = 0;
        state.stale = 0;
        setStatus('Running', T.running, 0, 0, 0);
        runB.Enable = 'off';
        stopB.Enable = 'on';
        state.timer = timer('ExecutionMode', 'fixedSpacing', 'Period', 1, 'TimerFcn', @(~, ~) poll());
        start(state.timer);
    end

    function poll()
        if ~isvalid(fig)
            stop(state.timer);
            delete(state.timer);
            return
        end
        t = state.run.read();
        if ~isempty(t)
            lines = splitlines(strtrim(t));
            stale = staleFolder(lines);           % MATLAB's start-up warnings about the saved path
            state.stale = state.stale + nnz(stale);
            lines = lines(~stale & ~cellfun(@isempty, lines));
            logBox.Value = [logBox.Value; lines];
            scroll(logBox, 'bottom');
        end
        [n, done, failed] = progress(logBox.Value);
        alive = state.run.running();
        if alive
            setStatus('Running', T.running, n, done, failed);
            return
        end
        stop(state.timer);
        delete(state.timer);
        runB.Enable = 'on';
        stopB.Enable = 'off';
        code = state.run.exitCode();
        if code == 0 && failed == 0
            setStatus('Finished', T.ok, n, n, failed);
        elseif code == 0
            setStatus(sprintf('Finished, %d failed', failed), T.failed, n, n, failed);
        else
            setStatus(sprintf('Stopped (exit %d)', code), T.failed, n, done, failed);
        end
        if state.stale > 0
            logBox.Value{end+1} = sprintf(['Note: MATLAB''s saved path lists %d folder(s) that no longer exist; ' ...
                'MATLAB warns about them at every start. Remove them in pathtool and save the path.'], state.stale);
            scroll(logBox, 'bottom');
        end
        showSummary(strjoin(logBox.Value, newline));
    end

    function setStatus(txt, colour, n, done, failed)
        statusL.Text = txt;
        lamp.Color = colour;
        if ~isempty(state.started)
            s = round(toc(state.started));
            clockL.Text = sprintf('%02d:%02d', floor(s / 60), mod(s, 60));
        end
        if n > 0
            bar.ColumnWidth = {sprintf('%gx', done), sprintf('%gx', n - done)};
            countL.Text = sprintf('%d of %d units  ·  %d failed', done, n, failed);
        else
            bar.ColumnWidth = {0, '1x'};
            countL.Text = '';
        end
    end

    function onStop()
        state.run.stop();
        statusL.Text = 'Stopping';
    end

    function showSummary(txt)
        out = regexp(txt, 'Output: ([^\r\n]+)', 'tokens', 'once');
        if isempty(out), return, end
        state.output = strtrim(out{1});              % offered by the Data check page
        d = dir(fullfile(strtrim(out{1}), 'reports', '*_summary.tsv'));
        if isempty(d), return, end
        [~, k] = max([d.datenum]);
        summary.Data = seecat.io.read_tsv(fullfile(d(k).folder, d(k).name));
        q = dir(fullfile(strtrim(out{1}), 'reports', '*_qc.html'));
        if ~isempty(q)
            qcB.ButtonPushedFcn = @(~, ~) web(fullfile(q(1).folder, q(1).name), '-browser');
            qcB.Visible = 'on';
        end
    end

    % ---- drawer ------------------------------------------------------------
    function toggleDrawer()
        openDrawer(main.RowHeight{3} < 40);
    end

    function openDrawer(on)
        if on
            main.RowHeight{3} = 210;
            fold.Icon = seecat.gui.icon('chevron-down');
        else
            main.RowHeight{3} = 31;
            fold.Icon = seecat.gui.icon('chevron-up');
        end
    end

    function copyLog()
        clipboard('copy', strjoin(logBox.Value, newline));
    end

    function showPane(which_)
        isLog = strcmp(which_, 'log');
        seecat.gui.segment([logTab, sumTab], [isLog, ~isLog]);
        logBox.Visible = onOff(isLog);
        summary.Visible = onOff(~isLog);
        openDrawer(true);
    end

    % ---- pages without a pipeline -----------------------------------------
    function [cg, card] = pageCard(parent, titleText, rows)
        card = uigridlayout(parent, [1 1], 'Padding', [1 1 1 1], 'BackgroundColor', T.border);   % 1 px outline
        cg = uigridlayout(card, [numel(rows) + 1, 3], 'ColumnWidth', {T.label, '1x', 30}, ...
            'RowHeight', [{22}, rows], 'RowSpacing', 6, 'ColumnSpacing', 10, ...
            'Padding', [14 12 12 10], 'BackgroundColor', T.panel);
        h = uilabel(cg, 'Text', titleText, 'FontSize', T.size.card, 'FontWeight', 'bold', 'FontColor', T.text);
        h.Layout.Column = [1 3];
    end

    function g = pageGrid(heights)
        g = uigridlayout(host, [numel(heights) + 1, 1], 'RowHeight', [num2cell(heights), {'1x'}], ...
            'Padding', [16 14 16 14], 'RowSpacing', 12, 'BackgroundColor', T.page);
    end

    function importPage()
        g = pageGrid(22 + 5 * T.row + 32 + 6 * 6 + 24);
        cg = pageCard(g, 'Import', [repmat({T.row}, 1, 5), {32}]);
        H = importHelp();
        kinds = {'folder', 'folder', '', '', 'file'};
        hint = {'DICOM or NIfTI', '', 'Empty: found automatically', 'Empty: one per scanning visit', ...
            'Empty: built-in recognition'};
        ed = gobjects(1, 5);
        for i = 1:5
            uilabel(cg, 'Text', H(i).label, 'FontColor', T.text2, 'Tooltip', H(i).tip);
            parent = cg;
            if ~isempty(kinds{i})
                parent = uigridlayout(cg, [1 2], 'ColumnWidth', {'1x', 30}, 'Padding', [0 0 0 0], ...
                    'ColumnSpacing', 6, 'BackgroundColor', T.panel);
            end
            k = i;
            ed(i) = uieditfield(parent, 'text', 'BackgroundColor', T.panel, 'FontColor', T.text, ...
                'Tooltip', H(i).tip, 'ValueChangingFcn', @(~, ~) importInfo(H(k)), ...
                'ValueChangedFcn', @(~, ~) importInfo(H(k)));
            ed(i).Placeholder = hint{i};
            if ~isempty(kinds{i})
                kind = kinds{i};
                uibutton(parent, 'Text', '', 'Icon', seecat.gui.icon('folder'), 'BackgroundColor', T.panel, ...
                    'Tooltip', 'Browse', 'ButtonPushedFcn', @(~, ~) pick(ed(k), kind));
            end
            uiimage(cg, 'ImageSource', seecat.gui.icon('info', T.hex.muted), 'Tooltip', 'About this option', ...
                'ImageClickedFcn', @(~, ~) importInfo(H(k)));
        end
        b2 = uigridlayout(cg, [1 4], 'ColumnWidth', {120, 150, 140, '1x'}, 'Padding', [0 0 0 0], ...
            'ColumnSpacing', 8, 'BackgroundColor', T.panel);
        b2.Layout.Row = 7;
        b2.Layout.Column = 2;
        uibutton(b2, 'Text', 'Convert', 'Icon', seecat.gui.icon('play', '#FFFFFF'), 'FontWeight', 'bold', ...
            'BackgroundColor', T.accent, 'FontColor', [1 1 1], 'ButtonPushedFcn', @(~, ~) convert(ed));
        sb = button(b2, 'Preview names', 'refresh', @(~, ~) preview(ed));
        sb.Tooltip = 'List every image and the BIDS name it will get, without writing anything';
        rb = button(b2, 'Save as rules', 'save', @(~, ~) saveRules(ed));
        rb.Tooltip = 'Turn the (edited) names in the Summary table into a rules file for the next subjects';
        seecat.gui.style(fig);
    end

    function importInfo(h)
        if strcmp(state.help, ['import:' h.label]), return, end
        setHelp(h.label, h.text, sprintf('Default:  %s\nBatch:  %s', h.default, h.batch));
        state.help = ['import:' h.label];
    end

    function [kind, args] = importArgs(ed)
        src = strtrim(ed(1).Value);
        if isempty(src) || ~exist(src, 'dir')
            error('SeeCAT:gui', 'Choose the source folder (DICOM or NIfTI) first.');
        end
        if isempty(strtrim(ed(2).Value))
            error('SeeCAT:gui', 'Choose the BIDS folder to write into.');
        end
        kind = seecat.bids.source_kind(src);
        args = {'sub', ed(3).Value, 'ses', ed(4).Value};
        if ~isempty(strtrim(ed(5).Value))
            args = [args, {'rules', strtrim(ed(5).Value)}];
        end
    end

    function R = runImport(kind, ed, args)
        if strcmp(kind, 'nifti')
            R = seecat.bids.from_nifti(strtrim(ed(1).Value), strtrim(ed(2).Value), args{:});
        else
            R = seecat.bids.from_dicom(strtrim(ed(1).Value), strtrim(ed(2).Value), args{:});
        end
    end

    function preview(ed)
        try
            [kind, args] = importArgs(ed);
        catch err
            uialert(fig, err.message, 'Preview names');
            return
        end
        msg = 'Reading the NIfTI folder ...';
        if strcmp(kind, 'dicom')
            msg = 'Converting the DICOM files to a temporary folder to read them ...';
        end
        d = uiprogressdlg(fig, 'Title', 'Preview names', 'Message', msg, 'Indeterminate', 'on');
        try
            info = struct('layout', '', 'ignored', {{}});
            if strcmp(kind, 'nifti')
                [~, ~, info] = seecat.bids.scan_nifti(strtrim(ed(1).Value), 'sub', ed(3).Value);
            elseif isempty(strtrim(ed(3).Value))
                [~, ~, info] = seecat.bids.scan_dicom(strtrim(ed(1).Value));
            end
            P = runImport(kind, ed, [args, {'dryrun', true}]);
        catch err
            close(d);
            uialert(fig, err.message, 'Preview names');
            return
        end
        close(d);
        state.plan = struct('src', strtrim(ed(1).Value), 'kind', kind);
        summary.Data = P;
        summary.ColumnEditable = strcmp(P.Properties.VariableNames, 'bids');
        named = ~cellfun(@isempty, P.bids);
        msg = {sprintf('%s folder. %s', upper(kind), info.layout)};
        msg{end+1} = sprintf('%d subject(s), %d image(s): %d get a BIDS name, %d are left out (see note).', ...
            numel(unique(P.subject)), height(P), nnz(named), nnz(~named));
        for k = 1:numel(info.ignored)
            msg{end+1} = sprintf('no subject: %s', info.ignored{k}); %#ok<AGROW>
        end
        msg{end+1} = ['Check the bids column of the Summary. Edit a name to change it, empty it to ' ...
            'leave the image out; Convert uses the table as it is. Save as rules names the next subjects alike.'];
        logBox.Value = msg;
        showPane('summary');
        main.RowHeight{3} = max(210, round(fig.Position(4) * 0.5));   % room to check the names
    end

    function convert(ed)
        try
            [kind, args] = importArgs(ed);
        catch err
            uialert(fig, err.message, 'Import to BIDS');
            return
        end
        usePlan = ~isempty(state.plan) && strcmp(state.plan.src, strtrim(ed(1).Value)) ...
            && istable(summary.Data) && all(ismember({'source', 'bids'}, summary.Data.Properties.VariableNames));
        if usePlan
            args = [args, {'names', summary.Data}];
        end
        d = uiprogressdlg(fig, 'Title', 'Import to BIDS', 'Indeterminate', 'on');
        try
            R = runImport(kind, ed, args);
            close(d);
            state.plan = [];
            summary.ColumnEditable = false;
            summary.Data = R;
            subs = unique(R.subject);
            bad = unique(R.subject(isnan(R.series) & cellfun(@isempty, R.description)));
            kept = contains(R.note, 'already in the dataset');
            msg = {sprintf('%d subject(s), %d image(s): %d copied, %d already there and kept, into %s', ...
                numel(subs), height(R), nnz(~cellfun(@isempty, R.bids) & ~kept), nnz(kept), ed(2).Value)};
            if usePlan
                msg{end+1} = 'Names from the previewed table were used.';
            end
            for k = 1:numel(bad)
                msg{end+1} = sprintf('sub-%s failed: %s', bad{k}, R.note{strcmp(R.subject, bad{k})}); %#ok<AGROW>
            end
            skip = R(cellfun(@isempty, R.bids) & ~isnan(R.series), :);
            [what, ~, j] = unique(strcat(skip.description, ' | ', regexprep(skip.note, '\d+ volumes', 'many volumes')));
            for k = 1:numel(what)
                rows = skip(j == k, :);
                msg{end+1} = sprintf('Not copied, %d subject(s): %s (%s)', numel(unique(rows.subject)), ...
                    rows.description{1}, rows.note{1}); %#ok<AGROW>
            end
            logBox.Value = msg;
            showPane('summary');
        catch err
            close(d);
            uialert(fig, err.message, 'Import to BIDS');
        end
    end

    function saveRules(ed)
        if isempty(state.plan) || ~istable(summary.Data) || ~ismember('bids', summary.Data.Properties.VariableNames)
            uialert(fig, 'Preview names first, and correct the names in the Summary table.', 'Save as rules', ...
                'Icon', 'info');
            return
        end
        [f, p] = uiputfile('*.json', 'Save the naming rules', 'bids_rules.json');
        figure(fig);
        if isequal(f, 0), return, end
        try
            r = seecat.bids.plan_rules(summary.Data, fullfile(p, f));
        catch err
            uialert(fig, err.message, 'Save as rules');
            return
        end
        ed(5).Value = fullfile(p, f);
        logBox.Value = {sprintf(['%d rule(s) written to %s and set as Rules: Convert and Preview names ' ...
            'now name every subject''s images the same way.'], numel(r), fullfile(p, f))};
        showPane('log');
    end

    function viewerPage()
        g = pageGrid(22 + 40 + 32 + 6 * 2 + 24);
        cg = pageCard(g, 'Viewer', {40, 32});
        t = uilabel(cg, 'Text', ['Orthogonal, single and mosaic views; thresholds by value or p with voxel ' ...
            'or cluster FWE and FDR; cluster tables with atlas labels; BrainNet Viewer surfaces.'], ...
            'FontColor', T.text2, 'WordWrap', 'on');
        t.Layout.Column = [1 3];
        bg = uigridlayout(cg, [1 3], 'ColumnWidth', {150, 150, '1x'}, 'Padding', [0 0 0 0], ...
            'ColumnSpacing', 8, 'BackgroundColor', T.panel);
        bg.Layout.Row = 3;
        bg.Layout.Column = [1 3];
        uibutton(bg, 'Text', 'Open a map', 'Icon', seecat.gui.icon('folder', '#FFFFFF'), 'FontWeight', 'bold', ...
            'BackgroundColor', T.accent, 'FontColor', [1 1 1], 'ButtonPushedFcn', @(~, ~) openMap());
        button(bg, 'Empty viewer', 'brain', @(~, ~) seecat.viewer());
        seecat.gui.style(fig);
    end

    function openMap()
        [f, p] = uigetfile({'*.nii;*.nii.gz', 'NIfTI images'}, 'Open a map');
        figure(fig);
        if isequal(f, 0), return, end
        seecat.viewer(fullfile(p, f));
    end

    function dataPage()
        g = uigridlayout(host, [1 1], 'Padding', [16 14 16 14], 'BackgroundColor', T.page);
        cg = pageCard(g, 'Runs', {T.row, T.row, '1x', 18, 32});
        uilabel(cg, 'Text', 'Folder', 'FontColor', T.text2);
        ed = uieditfield(cg, 'text', 'Value', state.output, 'BackgroundColor', T.panel, 'FontColor', T.text, ...
            'Tooltip', 'A BIDS dataset or a derivatives folder (SeeCAT or fMRIPrep)', 'ValueChangedFcn', @(~, ~) scan());
        uibutton(cg, 'Text', '', 'Icon', seecat.gui.icon('folder'), 'BackgroundColor', T.panel, 'Tooltip', 'Browse', ...
            'ButtonPushedFcn', @(~, ~) pickAndScan());
        uilabel(cg, 'Text', 'Series', 'FontColor', T.text2);
        sg2 = uigridlayout(cg, [1 3], 'ColumnWidth', {220, 90, '1x'}, 'Padding', [0 0 0 0], 'ColumnSpacing', 8, ...
            'BackgroundColor', T.panel);
        dd = uidropdown(sg2, 'Items', {'Preprocessed (desc-preproc)', 'Denoised (desc-denoised)', 'Raw (BIDS dataset)', ...
            'All BOLD images'}, 'ItemsData', {'preproc', 'denoised', 'raw', 'all'}, 'BackgroundColor', T.panel, ...
            'FontColor', T.text, 'ValueChangedFcn', @(~, ~) scan());
        button(sg2, 'Scan', 'refresh', @(~, ~) scan());
        found = uilabel(sg2, 'Text', '', 'FontColor', T.muted);
        tb = uitable(cg, 'RowName', {}, 'CellSelectionCallback', @(~, e) pickRow(e));
        tb.Layout.Row = 4;
        tb.Layout.Column = [1 3];
        note = uilabel(cg, 'Text', ['Highlighted: mean FD above 0.25 mm, or more than 20% of the volumes flagged ' ...
            'for motion. FD and flags come from each run''s confounds table.'], 'FontColor', T.icon, ...
            'FontSize', T.size.small);
        note.Layout.Row = 5;
        note.Layout.Column = [1 3];
        bg = uigridlayout(cg, [1 3], 'ColumnWidth', {160, 130, '1x'}, 'Padding', [0 0 0 0], 'ColumnSpacing', 8, ...
            'BackgroundColor', T.panel);
        bg.Layout.Row = 6;
        bg.Layout.Column = [1 3];
        uibutton(bg, 'Text', 'Open in viewer', 'Icon', seecat.gui.icon('activity', '#FFFFFF'), 'FontWeight', 'bold', ...
            'BackgroundColor', T.accent, 'FontColor', [1 1 1], 'Tooltip', 'Step through the volumes of the selected run', ...
            'ButtonPushedFcn', @(~, ~) openRun());
        button(bg, 'QC report', 'external', @(~, ~) openReport());
        seecat.gui.style(fig);
        R = table();
        row = [];
        if ~isempty(ed.Value)
            drawnow;
            scan();
        end

        function pickAndScan()
            pick(ed, 'folder');
            scan();
        end
        function scan()
            R = table();
            row = [];
            tb.Data = table();
            removeStyle(tb);
            found.Text = '';
            if isempty(ed.Value), return, end
            d = uiprogressdlg(fig, 'Title', 'Data check', 'Message', 'Reading headers and confounds tables ...', ...
                'Indeterminate', 'on');
            try
                R = seecat.qc.runs(ed.Value, dd.Value);
            catch err
                close(d);
                uialert(fig, err.message, 'Data check');
                return
            end
            close(d);
            if isempty(R)
                found.Text = 'No BOLD images of this kind in the folder';
                return
            end
            pct = compose('%d (%.0f%%)', R.flagged, R.flagged_pct);
            pct(isnan(R.flagged)) = {'–'};
            run = regexprep(R.run, '_(space|res|den|desc)-[a-zA-Z0-9]+', '');   % the same for every row
            tb.Data = table(run, R.volumes, num(R.tr, '%.3g'), num(R.mean_fd, '%.3f'), num(R.max_fd, '%.2f'), ...
                cellstr(pct), 'VariableNames', {'Run', 'Volumes', 'TR (s)', 'Mean FD (mm)', 'Max FD (mm)', 'Flagged'});
            tb.ColumnWidth = {'auto', 76, 70, 110, 110, 110};
            if any(R.flag)
                addStyle(tb, uistyle('BackgroundColor', [1 0.93 0.93], 'FontColor', T.failed), 'row', find(R.flag));
            end
            found.Text = sprintf('%d of %d highlighted', nnz(R.flag), height(R));
        end
        function pickRow(e)
            if ~isempty(e.Indices)
                row = e.Indices(1);
            end
        end
        function ok = chosen()
            if isempty(row) && height(R) == 1
                row = 1;
            end
            ok = ~isempty(row);
            if ~ok
                uialert(fig, 'Select a run in the table first.', 'Data check', 'Icon', 'info');
            end
        end
        function openRun()
            if ~chosen(), return, end
            d = uiprogressdlg(fig, 'Title', 'Data check', 'Message', ['Loading ' R.run{row} ' ...'], ...
                'Indeterminate', 'on');
            try
                seecat.viewer(R.file{row});
            catch err
                uialert(fig, err.message, 'Open in viewer');
            end
            close(d);
        end
        function openReport()
            if ~chosen(), return, end
            id = regexprep(R.run{row}, '_(space|res|den|desc)-[a-zA-Z0-9]+', '');
            sub = regexp(id, 'sub-([a-zA-Z0-9]+)', 'tokens', 'once');
            f = '';
            if ~isempty(sub)
                f = fullfile(ed.Value, ['sub-' sub{1}], [id '_desc-qc_report.html']);
            end
            if exist(f, 'file')
                web(f, '-browser');
            else
                uialert(fig, ['No QC report for this run. The Preprocessing and fMRIPrep denoising ' ...
                    'pipelines write one per run.'], 'QC report', 'Icon', 'info');
            end
        end
    end

    function qcPage()
        g = uigridlayout(host, [1 1], 'Padding', [16 14 16 14], 'BackgroundColor', T.page);
        cg = pageCard(g, 'Quality control', {T.row, '1x', 18, 32});
        uilabel(cg, 'Text', 'Derivatives folder', 'FontColor', T.text2);
        ed = uieditfield(cg, 'text', 'Value', state.output, 'BackgroundColor', T.panel, 'FontColor', T.text, ...
            'Tooltip', 'The output folder of Preprocessing or fMRIPrep denoising', 'ValueChangedFcn', @(~, ~) loadList());
        uibutton(cg, 'Text', '', 'Icon', seecat.gui.icon('folder'), 'BackgroundColor', T.panel, 'Tooltip', 'Browse', ...
            'ButtonPushedFcn', @(~, ~) pickAndLoad());
        tb = uitable(cg, 'RowName', {}, 'CellSelectionCallback', @(~, e) pickRow(e), ...
            'CellEditCallback', @(~, ~) edited());
        tb.Layout.Row = 3;
        tb.Layout.Column = [1 3];
        note = uilabel(cg, 'Text', ['Tick Exclude to leave a run (or T1w) out of Seed FC, Degree, Gradients, ' ...
            'Harmonize and Statistics; untick to keep it. Red: excluded; yellow: warnings. Save writes ' ...
            'reports/qc_exclusions.tsv; your decisions survive a new run of the pipeline.'], ...
            'FontColor', T.icon, 'FontSize', T.size.small);
        note.Layout.Row = 4;
        note.Layout.Column = [1 3];
        bg = uigridlayout(cg, [1 5], 'ColumnWidth', {150, 150, 130, 130, '1x'}, 'Padding', [0 0 0 0], ...
            'ColumnSpacing', 8, 'BackgroundColor', T.panel);
        bg.Layout.Row = 5;
        bg.Layout.Column = [1 3];
        qcSaveB = uibutton(bg, 'Text', 'Save decisions', 'Icon', seecat.gui.icon('save', '#FFFFFF'), 'FontWeight', 'bold', ...
            'BackgroundColor', T.accent, 'FontColor', [1 1 1], 'Enable', 'off', 'ButtonPushedFcn', @(~, ~) saveList());
        button(bg, 'Group report', 'external', @(~, ~) openGroup());
        button(bg, 'Run report', 'external', @(~, ~) openRun());
        button(bg, 'Reload', 'refresh', @(~, ~) loadList());
        status = uilabel(bg, 'Text', '', 'FontColor', T.muted);
        seecat.gui.style(fig);
        X = table();
        row = [];
        if ~isempty(ed.Value)
            drawnow;
            loadList();
        end

        function pickAndLoad()
            pick(ed, 'folder');
            loadList();
        end
        function loadList()
            tb.Data = table();
            removeStyle(tb);
            qcSaveB.Enable = 'off';
            try
                X = seecat.qc.exclusion_list(strtrim(ed.Value));
            catch err
                status.Text = err.message;
                X = table();
                return
            end
            D = table(X.exclude == 1, X.id, X.kind, X.site, X.mean_fd, X.max_translation, X.max_rotation, ...
                X.coverage, X.reg_brain_dice, X.reg_gm_corr, X.minutes_kept, X.bold_tsnr, X.t1_cnr, X.reasons, ...
                X.warnings, X.note, 'VariableNames', {'Exclude', 'Run / image', 'Kind', 'Site', 'Mean FD', ...
                'Max trans (mm)', 'Max rot (deg)', 'Coverage', 'Brain Dice', 'GM r (TPM)', 'Minutes kept', ...
                'tSNR (IQM)', 'CNR (T1w)', 'Reasons', 'Warnings', 'Note'});
            tb.Data = D;
            tb.ColumnEditable = [true, false(1, 14), true];
            tb.ColumnWidth = {60, 230, 50, 50, 70, 90, 85, 70, 75, 80, 85, 75, 75, 220, 220, 160};
            restyle();
            status.Text = sprintf('%d run(s), %d T1w; %d excluded', nnz(strcmp(X.kind, 'bold')), ...
                nnz(strcmp(X.kind, 'T1w')), nnz(X.exclude == 1));
        end
        function restyle()
            removeStyle(tb);
            D = tb.Data;
            w = find(~cellfun(@isempty, D.Warnings) & ~D.Exclude);
            if ~isempty(w), addStyle(tb, uistyle('BackgroundColor', [1 0.96 0.85]), 'row', w); end
            e = find(D.Exclude);
            if ~isempty(e), addStyle(tb, uistyle('BackgroundColor', [0.99 0.88 0.87]), 'row', e); end
        end
        function edited()
            restyle();
            qcSaveB.Enable = 'on';
            status.Text = 'Changed; Save to keep.';
        end
        function saveList()
            D = tb.Data;
            try
                seecat.qc.exclusion_list(strtrim(ed.Value), 'set', D.('Run / image'), D.Exclude, D.Note);
            catch err
                uialert(fig, err.message, 'Save decisions');
                return
            end
            loadList();
            status.Text = [status.Text '. Saved.'];
        end
        function pickRow(e)
            row = [];
            if ~isempty(e.Indices)
                row = e.Indices(1, 1);
            end
        end
        function openGroup()
            q = [dir(fullfile(ed.Value, 'reports', 'prep_qc.html')); dir(fullfile(ed.Value, 'reports', 'fmriprep_qc.html'))];
            if isempty(q)
                uialert(fig, 'No reports/prep_qc.html or fmriprep_qc.html in this folder.', 'Group report');
                return
            end
            web(fullfile(q(1).folder, q(1).name), '-browser');
        end
        function openRun()
            if isempty(row) || isempty(X)
                uialert(fig, 'Select a run in the table first.', 'Run report');
                return
            end
            id = X.id{row};
            sub = regexp(id, '^sub-[a-zA-Z0-9]+', 'match', 'once');
            f = fullfile(ed.Value, sub, [id '_desc-qc_report.html']);
            if strcmp(X.kind{row}, 'T1w')
                r = dir(fullfile(ed.Value, sub, '*_desc-qc_report.html'));
                if isempty(r)
                    return
                end
                f = fullfile(r(1).folder, r(1).name);      % the T1w IQMs are in its runs' reports
            end
            if exist(f, 'file')
                web(f, '-browser');
            end
        end
    end

    function pick(c, kind)
        if strcmp(kind, 'folder')
            p = uigetdir();
            if ~isequal(p, 0), c.Value = p; end
        else
            [f, p] = uigetfile('*.json');
            if ~isequal(f, 0), c.Value = fullfile(p, f); end
        end
        figure(fig);
    end

    function openManual()
        f = fullfile(fileparts(here), 'Doc', 'manual', 'index.html');
        if exist(f, 'file')
            web(f, '-browser');
        else
            web('https://www.nitrc.org/projects/seecat', '-browser');
        end
    end

    % ---- small helpers -----------------------------------------------------
    function b = button(parent, text, iconName, fn)
        b = uibutton(parent, 'Text', text, 'Icon', seecat.gui.icon(iconName), 'BackgroundColor', T.panel, ...
            'FontColor', T.text2);
        if ~isempty(fn)
            b.ButtonPushedFcn = fn;
        end
    end

    function h = caption(parent, text)
        h = uilabel(parent, 'Text', text, 'FontColor', T.muted, 'FontSize', T.size.small - 1, 'FontWeight', 'bold');
    end
end

function H = importHelp()
% Help for the Import to BIDS fields: side column text, tooltip, default and
% the matching seecat.bids.from_nifti / from_dicom argument
H = struct('label', {}, 'tip', {}, 'text', {}, 'default', {}, 'batch', {});
H(1).label = 'Source folder';
H(1).tip = 'DICOM files or NIfTI images: one subject, or a folder of subjects';
H(1).text = sprintf(['The folder with the data, arranged in any common way. SeeCAT looks at the ' ...
    'files: NIfTI images (.nii, .nii.gz, .img) are organised as they are, with their .json ' ...
    'sidecars when there are any; otherwise the DICOM files are converted with dcm2niix. The ' ...
    'folder is only read.\n\n' ...
    'Subjects come from sub-<label> folders, the shallowest level of folders named like IDs, ' ...
    'IDs at the start of the file names, or the PatientID; a name after the ID is dropped. ' ...
    'Preview names shows what was found.\n\n' ...
    'Examples\n' ...
    '  S_001/, S_002/  ->  sub-S001, sub-S002\n' ...
    '  sub173_zhangsan/2026-10-13/functional/...  ->  sub-173\n' ...
    '  FunRaw/S001/, T1Raw/S001/  ->  sub-S001\n' ...
    '  T1/S_001/ (DICOM)  ->  sub-S001']);
H(1).default = '(required)';
H(1).batch = 'from_nifti(src, bids_dir) / from_dicom(src, bids_dir)';

H(2).label = 'BIDS folder';
H(2).tip = 'The BIDS dataset to write into (created if missing)';
H(2).text = sprintf(['The BIDS dataset to write into; created if missing, and outside the source ' ...
    'folder. Images go to sub-<label>/[ses-<label>/]anat, func, fmap, ... as .nii.gz with a .json ' ...
    'sidecar, without names, birth dates or IDs. dataset_description.json is written if missing; ' ...
    'participants.tsv gets new subjects, with sex and age at the scan when the sidecars have them. ' ...
    'Images already there are kept, so importing again only adds what is missing.\n\n' ...
    'Example\n' ...
    '  D:/data/mystudy  ->  D:/data/mystudy/sub-173/func/sub-173_task-rest_bold.nii.gz\n\n' ...
    'A table of every image and where it went is written to code/seecat/.']);
H(2).default = '(required)';
H(2).batch = 'from_nifti(src, bids_dir)';

H(3).label = 'Subject';
H(3).tip = 'Label without "sub-", letters and digits. Empty: found from the folders';
H(3).text = sprintf(['The participant label, without "sub-": letters and digits only.\n\n' ...
    'Given: everything in the source folder is this subject.\n' ...
    'Empty: SeeCAT finds the subjects (Preview names lists them). A subject that fails is ' ...
    'reported and the others still go in.\n\n' ...
    'Examples\n' ...
    '  01  ->  sub-01\n' ...
    '  empty, folder S_001  ->  sub-S001\n' ...
    '  empty, folder sub173_zhangsan  ->  sub-173']);
H(3).default = '(empty: from folder names)';
H(3).batch = '''sub'', ''01''';

H(4).label = 'Session';
H(4).tip = 'Label without "ses-". Empty: no session folder for one visit, ses-1, ses-2, ... for several';
H(4).text = sprintf(['The session label, without "ses-": letters and digits only.\n\n' ...
    'Given: every image goes into this session.\n' ...
    'Empty: folders named ses-<label>, pre, post, baseline, visit1, ... give the session. ' ...
    'Otherwise a subject scanned in one visit gets no session folder, and several visits ' ...
    '(scan dates) become ses-1, ses-2, ... Importing a visit again keeps its session, and a ' ...
    'later visit gets the next number (recorded in code/seecat/from_dicom_sessions.tsv).\n\n' ...
    'Examples\n' ...
    '  pre  ->  sub-01/ses-pre/\n' ...
    '  empty, two visits  ->  ses-1/, ses-2/\n' ...
    '  empty, one visit  ->  sub-01/anat/']);
H(4).default = '(empty: from folders or scan dates)';
H(4).batch = '''ses'', ''pre''';

H(5).label = 'Rules (JSON)';
H(5).tip = 'Naming rules (seecat.bids.dicom_rules); Save as rules writes one';
H(5).text = sprintf(['A JSON file of rules that name the images. Each rule matches sidecar ' ...
    'fields (regular expressions, case-insensitive; also Path and Volumes) and gives datatype, ' ...
    'suffix and entities, or "skip": true; the first rule that matches wins.\n\n' ...
    'Empty: built-in recognition. 3D T1w (MPRAGE, SPGR, ...), resting BOLD, task BOLD named ' ...
    'from the series (Math_AI_trust2 -> task-mathaitrust run-2), field maps (magnitude1/2 + ' ...
    'phasediff, or epi) with IntendedFor, single-band references (sbref of the next run); ' ...
    'localizers and phase images left out.\n\n' ...
    'Easiest: Preview names, correct the names in the Summary table, Save as rules, then ' ...
    'import all subjects with it.\n\n' ...
    'Example\n' ...
    '  [{"match": {"SeriesDescription": "^IGT\\\\d*$"},\n' ...
    '    "datatype": "func", "suffix": "bold",\n' ...
    '    "entities": {"task": "gambling"}}]']);
H(5).default = '(empty: built-in recognition)';
H(5).batch = '''rules'', ''my_rules.json''';
end

function [n, done, failed] = progress(lines)
% Units in the run and how many have finished, from seecat.run's log
txt = strjoin(lines, newline);
tok = regexp(txt, '(\d+) unit\(s\)', 'tokens', 'once');
n = 0;
if ~isempty(tok)
    n = str2double(tok{1});
end
stamp = '\d{4}-\d\d-\d\d \d\d:\d\d:\d\d  ';
ok = numel(regexp(txt, ['^' stamp '\[[^\]]+\] finished (\(|on )'], 'start', 'lineanchors'));   % '[unit] finished ...'
failed = numel(regexp(txt, ['^' stamp '\[[^\]]+\] FAILED: '], 'start', 'lineanchors'));
done = min(n, ok + failed);
end

function tf = staleFolder(lines)
% Lines of MATLAB's warning that a folder on the saved path does not exist
% (English and Chinese MATLAB), including the indented "In ..." trace lines
tf = contains(lines, {'nonexistent or not a directory', '名称不存在或不是目录'});
end

function v = getPath(s, p)
for k = strsplit(p, '.')
    s = s.(k{1});
end
v = s;
end

function s = onOff(b)
if b, s = 'on'; else, s = 'off'; end
end

function c = num(x, f)
% Numbers as text for a table, '–' for NaN
c = cellstr(compose(f, x));
c(isnan(x)) = {'–'};
end

function [cfg, spec] = defaults()
% DEFAULTS  Default configuration of multi-site harmonisation.
%   [cfg, spec] = seecat.config('harmonize')
%
% Input: per-subject maps in a SeeCAT derivatives folder (from Seed FC,
% Degree or Gradients), chosen by entities as in Statistics, and the site
% of each subject from participants.tsv. Output: the same maps harmonised,
% next to them, with the desc label extended by cfg.label (desc-PCC ->
% desc-PCCComBat), ready for Statistics. Example:
%   cfg = seecat.config('harmonize');
%   cfg.input_dir = '.../derivatives/seecat';
%   cfg.maps = struct('desc', 'PCC', 'stat', 'z');
%   cfg.site = 'site';  cfg.covariates = {'diagnosis', 'sex'};  cfg.nonlinear = {'age'};

[cfg, spec] = seecat.util.common_defaults();
cfg = catstruct(struct('pipeline', 'harmonize', 'input_dir', ''), cfg);
cfg.maps = struct();               % entity selector, as in Statistics
cfg.participants = '';             % participants.tsv; default: found from input_dir
cfg.site = 'site';                 % participants.tsv column with the site (scanner) of each subject
cfg.method = 'combat';             % combat combat_nonparam combat_noeb combat_mean combat_gam covbat lm ica_dp dered
cfg.covariates = {};               % columns whose effects are kept (numbers: linear; text: categories)
cfg.nonlinear = {};                % numeric columns kept as smooth (spline) effects, e.g. age
cfg.spline_df = 3;                 % degrees of freedom of each spline
cfg.ref_site = '';                 % a site left unchanged (others mapped onto it); '' = none
cfg.covbat_var = 0.95;             % covbat: share of variance of the harmonised components
cfg.ica_loadings = {};             % numeric ICA subject-loading columns in participants.tsv
cfg.ica_alpha = 0.05;
cfg.ica_correction = 'bonferroni';
cfg.dered_python = '';             % interpreter in the optional DeRed environment
cfg.dered_weights = '';            % Weights/ATV - HUH from DeRed
cfg.dered_orientation = 'coronal';
cfg.dered_mode = 'reuse';          % reuse a fitted model, or train then apply
cfg.dered_source = '';             % site labels are the input folder names
cfg.dered_target = '';
cfg.dered_training_dir = '';       % separate root with matched slices at both sites
cfg.dered_validation_dir = '';     % optional target scans matched to the application PNGs
cfg.dered_store_id_hashes = false;   % opt in to storing participant linkage in a reusable model
cfg.dered_epochs = 100;            % SeeCAT starting value; validate in held-out subjects
cfg.dered_bundle = '';             % saved SeeCAT model including target site factors
cfg.heron_python = '';
cfg.heron_repo = '';
cfg.heron_checkpoint = '';
cfg.heron_reference_list = '';
cfg.heron_site = '';
cfg.heron_subject = '';
cfg.ica_dp2_screen = {};           % optional scheme 2 screening columns (A_set)
cfg.ica_dp2_ires = [];             % repeatability index per ICA component (scheme 2)
cfg.mask = 'gm';                   % voxels harmonised: 'gm', 'brain' or a mask file (and non-zero in every map)
cfg.label = 'ComBat';              % appended to the desc label of the outputs

cfg.qc_exclusions = true;         % leave out runs excluded in reports/qc_exclusions.tsv
v = seecat.util.validators;
methods = {'combat', 'combat_nonparam', 'combat_noeb', 'combat_mean', 'combat_gam', 'covbat', 'lm', 'ica_dp', 'ica_dp2', 'dered', 'heron'};
spec = [
    {
    'pipeline',     @(x) isequal(x, 'harmonize'),                  '''harmonize'''
    'input_dir',    @(x) v.text(x) && exist(x, 'dir') == 7,        'a derivatives folder, or the DeRed PNG data folder'
    'maps',         @(x) isstruct(x) && isscalar(x), 'a struct of entity selectors (e.g. desc and stat)'
    'participants', @(x) v.text(x) && (isempty(x) || exist(x, 'file') == 2), 'empty or a participants.tsv file'
    'site',         @(x) v.text(x) && ~isempty(x),                  'a participants.tsv column'
    'method',       v.oneof(methods),                               strjoin(methods, ', ')
    'covariates',   @(x) iscellstr(x),                              'a cell array of participants columns' %#ok<ISCLSTR>
    'nonlinear',    @(x) iscellstr(x),                              'a cell array of numeric participants columns' %#ok<ISCLSTR>
    'spline_df',    @(x) v.count(x) && x >= 1 && x <= 10,           'an integer from 1 to 10'
    'ref_site',     v.text,                                         'empty or a site'
    'covbat_var',   @(x) isnumeric(x) && isscalar(x) && x > 0 && x <= 1, 'a share in (0, 1]'
    'ica_loadings', @(x) iscellstr(x) && numel(unique(x)) == numel(x), 'unique ICA loading column names'
    'ica_alpha', @(x) isnumeric(x) && isscalar(x) && isreal(x) && x > 0 && x < 1, 'a significance level between 0 and 1 (exclusive)'
    'ica_correction', v.oneof({'bonferroni','fdr_bh','none'}), 'bonferroni, fdr_bh or none'
    'dered_mode', v.oneof({'train','reuse'}), 'train or reuse'
    'dered_source', v.text, 'source site folder name'
    'dered_target', v.text, 'target site folder name'
    'dered_validation_dir', v.text, 'optional root with matched target scans for paired evaluation'
    'dered_training_dir', v.text, 'paired training image root'
    'dered_store_id_hashes', v.flag, 'true or false'
    'dered_epochs', @(x) v.count(x) && x >= 1, 'a positive integer'
    'dered_bundle', v.text, 'SeeCAT DeRed model ZIP'
    'dered_python', v.text, 'a Python executable path'
    'dered_weights', v.text, 'the DeRed weights directory'
    'dered_orientation', v.oneof({'coronal','sagittal','transverse'}), 'coronal, sagittal or transverse'
    'heron_python', v.text, 'Python executable'
    'heron_repo', v.text, 'HERON code folder'
    'heron_checkpoint', v.text, 'Trained checkpoint'
    'heron_reference_list', v.text, 'Reference datalist'
    'heron_site', v.text, 'Reference site ID'
    'heron_subject', v.text, 'Reference subject ID'
    'ica_dp2_screen', @(x) iscellstr(x) && numel(unique(x)) == numel(x), 'unique ICA screening columns'
    'ica_dp2_ires', @(x) isnumeric(x) && isreal(x) && (isempty(x) || isvector(x)) && all(isfinite(x(:))), 'finite component repeatability scores'
    'mask',         @(x) v.text(x) && (any(strcmp(x, {'gm', 'brain'})) || exist(x, 'file') == 2), '''gm'', ''brain'' or a mask file'
    'label',        @(x) v.text(x) && ~isempty(regexp(x, '^[a-zA-Z0-9]+$', 'once')), 'letters and digits'
    'qc_exclusions', v.flag, 'true or false'
    }
    spec];
end

function s = catstruct(a, b)
s = a;
for f = fieldnames(b)'
    s.(f{1}) = b.(f{1});
end
end

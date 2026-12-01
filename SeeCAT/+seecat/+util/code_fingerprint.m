function h = code_fingerprint()
% CODE_FINGERPRINT  Hash of SeeCAT's computing code and bundled templates.
%   h = seecat.util.code_fingerprint()
%
% The contents of every .m file of the +seecat package except the window
% code (+gui, +view), bundled templates, and MATLAB and SPM versions.
% seecat.run stores it with each finished unit and redoes the
% unit when it changes, so results of an older SeeCAT (even with the same
% version string, e.g. 2.0.0-dev) are not reused.
%
% Each call lists the files (names, sizes, dates): the contents are read
% again only when that list changed, so an edit to the code in a running
% MATLAB session (or an update unpacked over the installation) is found
% at the next seecat.run, without restarting MATLAB.

persistent cache
root = fileparts(fileparts(mfilename('fullpath')));        % +seecat
m = dir(fullfile(root, '**', '*.m'));
rel = strrep(fullfile({m.folder}, {m.name}), [root filesep], '');
keep = ~startsWith(rel, {['+gui' filesep], ['+view' filesep]});
m = m(keep);
rel = rel(keep);
[rel, ord] = sort(rel);
m = m(ord);
t = dir(fullfile(fileparts(root), 'templates', '**', '*'));
t = t(~[t.isdir]);
tpl = sort(arrayfun(@(d) sprintf('%s|%s|%d|%.10f',d.folder,d.name,d.bytes,d.datenum),t,'UniformOutput',false));
environment = {version,computer,which('spm')};
if ~isempty(environment{3})
    % SPM identifies its release from the Contents.m next to spm.m.
    releaseFile = fullfile(fileparts(environment{3}),'Contents.m');
    if isfile(releaseFile)
        environment{end+1} = seecat.util.file_md5(releaseFile);
    end
end
stamp = [strcat(rel(:), '|', arrayfun(@(d) sprintf('%d|%.8f', d.bytes, d.datenum), m(:), 'UniformOutput', false)); tpl(:); environment(:)];
if isstruct(cache) && strcmp(cache.root, root) && isequal(cache.stamp, stamp)
    h = cache.h;
    return
end
parts = cell(numel(rel), 1);
for i = 1:numel(rel)
    parts{i} = [strrep(rel{i}, '\', '/') '|' seecat.util.file_md5(fullfile(root, rel{i}))];
end
templateRoot = fullfile(fileparts(root),'templates');
templates = cell(numel(t),1);
for i = 1:numel(t)
    file = fullfile(t(i).folder,t(i).name);
    relative = strrep(file(numel(templateRoot)+2:end),'\','/');
    templates{i} = [relative '|' seecat.util.file_md5(file)];
end
h = seecat.util.hash(struct('code',{parts},'templates',{sort(templates)},'environment',{environment}));
cache = struct('root', root, 'stamp', {stamp}, 'h', h);
end

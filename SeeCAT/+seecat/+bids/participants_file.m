function f = participants_file(root)
% PARTICIPANTS_FILE  Locate the participants table for a derivatives folder.
% A local table overrides metadata links. The standard BIDS parent layout
% remains a fallback for older derivatives without a usable source link.
f = fullfile(root,'participants.tsv');
if isfile(f), return, end
links = {};
description = fullfile(root,'dataset_description.json');
if isfile(description)
    d = jsondecode(fileread(description));
    if isfield(d,'DatasetLinks') && isstruct(d.DatasetLinks) && isfield(d.DatasetLinks,'raw')
        links{end+1} = d.DatasetLinks.raw;
    end
    if isfield(d,'SourceDatasets')
        sources = d.SourceDatasets;
        if isstruct(sources), sources = num2cell(sources); end
        if iscell(sources)
            for i = 1:numel(sources)
                source = sources{i};
                if isstruct(source) && isfield(source,'URL')
                    links{end+1} = source.URL; %#ok<AGROW>
                end
            end
        end
    end
end
for i = 1:numel(links)
    src = localFolder(links{i},root);
    if isempty(src), continue, end
    f = fullfile(src,'participants.tsv');
    if isfile(f), return, end
    f = fullfile(fileparts(fileparts(src)),'participants.tsv');
    if isfile(f), return, end
end
f = fullfile(fileparts(fileparts(root)),'participants.tsv');
if ~isfile(f), f = ''; end
end

function path = localFolder(link,root)
path = '';
if ~ischar(link) || ~isrow(link) || isempty(link), return, end
if ispc && ~isempty(regexp(link,'^file://[A-Za-z]:[/\\]','once'))
    % Legacy SeeCAT concatenated file:// directly with a Windows drive path.
    legacy = link(8:end);
    if isfolder(legacy), path = legacy; return, end
    link = ['file:///' strrep(legacy,'\','/')];
end
try
    if startsWith(link,'file:','IgnoreCase',true)
        uri = java.net.URI(link);
        if ispc && ~isempty(uri.getHost()) && isempty(uri.getRawUserInfo()) && uri.getPort()==-1 && ...
                isempty(uri.getRawQuery()) && isempty(uri.getRawFragment())
            path = ['\\' char(uri.getHost()) strrep(char(uri.getPath()),'/','\')];
        else
            path = char(java.io.File(uri).getPath());
        end
    elseif isfolder(link) && ~isempty(regexp(link,'^(?:[A-Za-z]:[/\\]|[/\\])','once'))
        path = link;
    elseif isempty(regexp(link,'^[A-Za-z][A-Za-z0-9+.-]*:|^//','once'))
        base = char(java.io.File(root).toURI().toString());
        if ~endsWith(base,'/'), base = [base '/']; end
        if isfolder(fullfile(root,link))
            path = fullfile(root,link);
        else
            uri = java.net.URI(base).resolve(link);
            path = char(java.io.File(uri).getPath());
        end
    end
catch
    % Malformed or unsupported URI. Other metadata links may still work.
end
if ~isfolder(path), path = ''; end
end

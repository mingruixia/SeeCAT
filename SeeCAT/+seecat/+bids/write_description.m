function write_description(output_dir,source_dir,sourceName,relativeLink)
% Register the BIDS URI prefix used in sidecars without replacing other metadata.
% With relativeLink, keep sibling datasets portable when they move together.
if nargin < 4, relativeLink = false; end
if nargin < 3, sourceName = 'raw'; end
if nargin < 2, source_dir = ''; end
out = seecat.util.canonical_path(output_dir);
if ~isempty(source_dir)
    [src,a] = seecat.util.canonical_path(source_dir);
    [~,b] = seecat.util.canonical_path(out);
    if strcmp(a,b) && ~strcmp(sourceName,'seecat')
        error('SeeCAT:config','The output folder is the input folder (%s); choose another one.',src);
    end
    if strcmp(a,b)
        link = '.';
    else
        link = datasetLink(src,out,relativeLink);
    end
end
% Multiple pipeline plans may add different prefixes to the same description.
lockdir = fullfile(out,'logs','locks','dataset_description');
timer = tic;
while true
    [lock,holder] = seecat.util.unit_lock(lockdir,'dataset_description');
    if ~isempty(lock), break, end
    if toc(timer)>10, error('SeeCAT:bids','Dataset description is locked by %s.',holder); end
    pause(0.1);
end
file = fullfile(out,'dataset_description.json');
if isfile(file)
    original = fileread(file);
    d = jsondecode(original);
    if isempty(source_dir), return, end
else
    d = struct('Name','SeeCAT outputs','BIDSVersion','1.10.0','DatasetType','derivative', ...
        'GeneratedBy',{{struct('Name','SeeCAT','Version',seecat.version())}});
    if ~isempty(source_dir) && ~strcmp(a,b)
        d.SourceDatasets = {struct('URL',link)};
    end
end
if ~isempty(source_dir)
    if isfield(d,'DatasetLinks') && isfield(d.DatasetLinks,sourceName)
        previous = d.DatasetLinks.(sourceName);
        if strcmp(previous,link) || strcmp(a,b), return, end
        % Accept equivalent existing relative or file URI links.
        base = java.io.File(out).toURI();
        if ~endsWith(char(base.toString()),'/'), base = java.net.URI([char(base.toString()) '/']); end
        uri = base.resolve(previous);
        if strcmp(char(uri.getScheme()),'file') && java.io.File(uri).getCanonicalFile().equals(java.io.File(src).getCanonicalFile())
            return
        end
        error('SeeCAT:bids','DatasetLinks.%s already identifies another dataset in %s.',sourceName,file);
    end
    d.DatasetLinks.(sourceName) = link;
end
tmp = [tempname(out) '.json'];
cleanup = onCleanup(@() removeTemp(tmp));
if exist('original','var')
    % Insert only the new member: decoding and re-encoding a user's JSON
    % would collapse singleton arrays such as GeneratedBy and SourceDatasets.
    txt = insertLink(original,sourceName,link);
    fid = fopen(tmp,'w','n','UTF-8');
    if fid < 0, error('SeeCAT:io','Cannot write %s',tmp); end
    closeFile = onCleanup(@() fclose(fid));
    fprintf(fid,'%s',txt);
    clear closeFile
else
    seecat.util.write_json(tmp,d);
end
movefile(tmp,file,'f');
end

function link = datasetLink(src,out,relativeLink)
source = java.io.File(src);
link = char(source.toURI().toASCIIString());
if ~relativeLink, return, end
from = java.io.File(out).toPath();
to = source.toPath();
if ~from.getRoot().equals(to.getRoot()), return, end
rel = strrep(char(from.relativize(to).toString()),'\','/');
uri = java.net.URI([],[],['/' rel],[]);
encoded = char(uri.toASCIIString());
link = encoded(2:end);   % drop leading slash
end

function txt = insertLink(txt,name,value)
tokens = regexp(txt,'"(?:\\.|[^"\\])*"|[{}\[\]:]','match');
positions = regexp(txt,'"(?:\\.|[^"\\])*"|[{}\[\]:]','start');
depth = 0;
member = [jsonencode(name) ':' jsonencode(value)];
for i = 1:numel(tokens)
    t = tokens{i};
    if depth == 1 && startsWith(t,'"') && strcmp(jsondecode(t),'DatasetLinks') && ...
            i+2 <= numel(tokens) && strcmp(tokens{i+1},':') && strcmp(tokens{i+2},'{')
        at = positions(i+2);
        separator = '';
        if ~strcmp(tokens{i+3},'}'), separator = ','; end
        txt = [txt(1:at) member separator txt(at+1:end)];
        return
    end
    depth = depth + any(strcmp(t,{'{','['})) - any(strcmp(t,{'}',']'}));
end
at = positions(1);
member = ['"DatasetLinks":{' member '}'];
if ~strcmp(tokens{2},'}'), member = [member ',']; end
txt = [txt(1:at) member txt(at+1:end)];
end

function removeTemp(f)
if isfile(f), delete(f); end
end

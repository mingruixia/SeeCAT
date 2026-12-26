function h = output_digest(manifest,root)
files = strip(splitlines(string(fileread(manifest))));
files(files=="") = [];
if isempty(files), error('SeeCAT:output','Empty output manifest.'); end
[~,base] = seecat.util.canonical_path(root);
parts = cell(numel(files),2);
for j = 1:numel(files)
    [f,key] = seecat.util.canonical_path(fullfile(root,char(files(j))));
    if ~startsWith(key,[base '/']), error('SeeCAT:output','Invalid output path.'); end
    parts(j,:) = {char(files(j)),seecat.util.file_md5(f)};
end
h = seecat.util.hash(parts);
end

function P = read_participants(f,factors,missingCodes,raw)
% Read as text first. A code such as 001 is not necessarily a number.
if nargin<2, factors={}; end
if nargin<3, missingCodes={}; end
if nargin<4, raw=false; end
lines = regexp(fileread(f,'Encoding','UTF-8'),'\r\n|\n|\r','split');
if isempty(lines{end}), lines(end)=[]; end
if isempty(lines), error('SeeCAT:bids','Empty participant table: %s',f); end
lines{1} = regexprep(lines{1},'^\xFEFF','');
split = @(s) strsplit(s,sprintf('\t'),'CollapseDelimiters',false);
names = split(lines{1});
if ~ismember('participant_id',names) || numel(unique(names))~=numel(names) || any(cellfun(@isempty,names))
    error('SeeCAT:bids','Invalid column names or missing participant_id in %s.',f);
end
rows = cell(numel(lines)-1,numel(names));
for j = 2:numel(lines)
    fields = split(lines{j});
    if numel(fields)~=numel(names), error('SeeCAT:bids','Malformed row %d in %s.',j,f); end
    rows(j-1,:) = fields;
end
P = cell2table(rows,'VariableNames',names);
ids = rows(:,strcmp(names,'participant_id'));
if any(cellfun(@isempty,regexp(ids,'^sub-[a-zA-Z0-9]+$','once')))
    error('SeeCAT:bids','Invalid participant_id in %s.',f);
end
[~,first] = unique(ids);
duplicate = setdiff(1:numel(ids),first);
if ~isempty(duplicate)
    error('SeeCAT:bids','Duplicate participant_id %s in %s.',ids{duplicate(1)},f);
end
if raw, return, end
for j = 1:numel(names)
    k = names{j};
    if strcmp(k,'participant_id'), continue, end
    v = rows(:,j);
    missing = ismember(lower(strtrim(v)),[{'','n/a','nan'},lower(missingCodes(:)')]);
    v(missing) = {''};
    x = str2double(v);
    if ~ismember(k,factors) && all(missing | ~isnan(x)) && isreal(x)
        P.(k) = x;
    else
        P.(k) = v;
    end
end
end

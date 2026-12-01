function prefix = derivative_prefix(cfg)
% URI prefix for a source in the input derivatives dataset.
[~,inputKey] = seecat.util.canonical_path(cfg.input_dir);
[~,outputKey] = seecat.util.canonical_path(cfg.output_dir);
if strcmp(inputKey,outputKey)
    prefix = 'bids::';
else
    prefix = 'bids:seecat:';
end
end

function rel = output_name(source,label)
% Relative path of the harmonized derivative of this source map.
ent = seecat.bids.parse_name(source);
if isfield(ent,'desc'), label = [ent.desc label]; end
rel = seecat.bids.deriv_name(source,'desc',label);
end

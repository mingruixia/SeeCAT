function m = analysis_mask(spec, hdr)
switch spec
    case 'brain'
        m = true(hdr.dim);
    case 'gm'
        vox = mean(sqrt(sum(hdr.mat(1:3, 1:3) .^ 2)));
        res = 3;
        if abs(vox - 2) < abs(vox - 3)
            res = 2;
        end
        here = fileparts(fileparts(fileparts(mfilename('fullpath'))));
        m = seecat.io.read_nii(fullfile(here, 'templates', sprintf('tpl-IXI549Space_res-%d_label-GM_mask.nii', res)), ...
            'Ref', hdr, 'Interp', 0) > 0;
    otherwise
        m = seecat.io.read_nii(spec, 'Ref', hdr, 'Interp', 0) > 0;
end
end

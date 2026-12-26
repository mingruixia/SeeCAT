# SeeCAT

SeeCAT is a MATLAB toolbox for brain functional connectivity analysis of
resting-state fMRI: preprocessing, denoising, seed-based functional
connectivity, voxel-wise degree centrality, connectivity gradients,
multi-site harmonisation, group statistics and viewing,
from a BIDS dataset to BIDS-derivatives outputs.

Version 2.0 is a rewrite. The core pipelines use SPM and no longer use
the `FunImgARW…` folder layout of 1.x.

## Development

| Version | When |
|---|---|
| 1.0 beta | working copy of March 2024 |
| 2.0 rewrite | started 30 October 2026 |
| 2.0.0 | released 6 November 2026 |
| 2.1.0 | released 26 December 2026 |

## Requirements

- MATLAB R2025a is the development environment. SeeCAT displays a notice
  on older releases. Parallel Computing Toolbox is optional for parallel
  processing.
- SPM25, or SPM12 r7771 or later.
- Optional harmonisation models: DeRed uses a dedicated Python environment. HERON uses the authors’ Python code, compatible PyTorch environment and trained checkpoint.
- Optional: BrainNet Viewer 2.0, for surface and network figures.

dcm2niix (for importing DICOM) is included in the release zip.

## Install

1. Download [SeeCAT-2.1.0.zip](https://github.com/mingruixia/SeeCAT/releases/download/v2.1.0/SeeCAT-2.1.0.zip) from GitHub Releases and unzip it. Choose the named package for the PDF manuals and dcm2niix.
2. In MATLAB:

   ```matlab
   addpath('path/to/spm');
   addpath('path/to/SeeCAT-2.1.0/SeeCAT');
   savepath   % optional
   ```

On macOS, if dcm2niix is blocked the first time, allow it in System
Settings → Privacy & Security, or run
`xattr -dr com.apple.quarantine SeeCAT-2.1.0/external`.

The bundled Linux dcm2niix needs glibc 2.29 or later (Ubuntu 20.04+, Debian
11+, RHEL/Rocky 9+). On older systems install dcm2niix yourself (for example
`pip install dcm2niix`) and put it on the PATH or set `SEECAT_DCM2NIIX`;
SeeCAT uses it when the bundled copy does not run.

## Use

The main window:

```matlab
SeeCAT
```

Every pipeline also runs from a script. The window's Save button writes the
same JSON file.

```matlab
cfg = seecat.config('prep');                 % preprocessing defaults
cfg.bids_dir   = 'D:/data/ds000030';
cfg.subjects   = {'10159', '10171'};         % empty = all
cfg.n_workers  = 4;
seecat.run(cfg);                             % writes derivatives/seecat

cfg = seecat.config('fc');                   % seed-based FC
cfg.input_dir = 'D:/data/ds000030/derivatives/seecat';
cfg.seeds = struct('name', {'PCC'}, 'center', {[0 -53 26]}, 'radius', 6);
seecat.run(cfg);

seecat.run('my_study_stat.json');            % a saved config
seecat.viewer('group/.../..._stat-t_statmap.nii.gz')
```

| Pipeline | What it does |
|---|---|
| `prep` | slice timing, realign, coregistration, segmentation, normalisation, confounds, censoring, denoising, smoothing; MRIQC image quality metrics, QC exclusions, optional VBM maps |
| `fmriprep` | the same denoising, from fMRIPrep outputs |
| `fc` | seed-based connectivity maps (r and Fisher z) |
| `degree` | voxel-wise degree and strength |
| `gradient` | connectivity gradients (diffusion map embedding, as BrainSpace) on voxel or atlas nodes, aligned across runs |
| `harmonize` | multi-site harmonisation: ICA-DP and ICA-DP2 for maps with subject ICA loadings, DeRed paired-site training and model reuse for structural PNG slices, HERON reference-conditioned inference for structural T1 images, and per-subject maps with ComBat (parametric, non-parametric, no EB, location only), ComBat-GAM, CovBat, linear regression |
| `stat` | GLM group statistics (one-sample, two-sample, paired, ANOVA, regression) with RFT, FDR and TFCE (permutation) inference, plus voxelwise GAMLSS for normal and sinh–arcsinh responses |

For GAMLSS, choose **Statistics → Design → gamlss**, select one map per participant and set the predictors for each distribution parameter. Start with `normal` and inspect the fit-status map before interpreting coefficients. See [Statistics](Doc/manual/en/index.html#s6-10) or [统计分析](Doc/manual/zh/index.html#s6-10).

Use **Factors** for numeric category codes and **Missing codes** for additional missing values such as `-999`. To keep valid zeros, supply a coverage or grey-matter mask and set **Zero values** to `include`. Open the original T or F map with its matching JSON and analysis mask to apply a new correction in Viewer.

In **Harmonize**, choose one registered 3-D map per participant for map-based methods. Use different output labels for overlapping selections. Rerun older analyses without output checksums before comparing corrected maps. Use a fresh installation folder if you downloaded an earlier 2.1.0 package.

For step-by-step input preparation, model choices, and output formats, see the Harmonize section in the [English manual](Doc/manual/en/index.html#s6-9) or [中文手册](Doc/manual/zh/index.html#s6-9).

Import to BIDS: `seecat.bids.from_dicom(dicom_dir, bids_dir)` converts DICOM
folders, and `seecat.bids.from_nifti(nifti_dir, bids_dir)` organises NIfTI
images (scanner and platform exports with .json sidecars, or older .nii/.img
data). Both find the subjects from the folder tree and the headers (one folder
per subject, modality folders with subject folders inside, deeper trees),
make sessions from session folders or scan dates, and name T1w, BOLD (task from
the series name), field maps (with IntendedFor) and single-band references.
`'dryrun', true` returns the names for checking; an edited plan goes back in
with `'names'`, and `seecat.bids.plan_rules` saves it as rules for the next
subjects. Give `'sub'` and `'ses'` to set the labels yourself.

Each run writes an HTML QC report per subject and per dataset. The Data check
page lists every BOLD run's volumes, TR and head motion, and the viewer steps
through a 4D series volume by volume.

## Manual

The user manual, in English and Chinese, is in `Doc/manual`: open
`Doc/manual/index.html`, or the PDFs `SeeCAT_Manual_EN.pdf` and
`SeeCAT_Manual_ZH.pdf` in the release. The window's Manual button opens it.
It covers every module and option and works through a three-site example.

## Licence

GPL-3.0-or-later; see `LICENSE`. Bundled third-party files and their terms
are listed in `THIRD_PARTY_NOTICES`.

Mingrui Xia, State Key Laboratory of Cognitive Neuroscience and Learning,
Beijing Normal University.

# Computation speed and measurements

The November 2026 review proposed the optimizations below. The NIfTI, Degree and GLM
measurements are from December 1 and use MATLAB R2025a, the development reference version. The December 2 review tested correctness on R2026a Update 5. Figures in the remaining proposals are estimates.

Reference machine: 64 cores, 256 GB RAM, NVIDIA RTX 3080 Ti (12 GB; strong
in single precision, double precision about 1/64 of it, so a GPU only pays
off in single precision).

## NIfTI reads onto a reference grid

The reader now parses each input file's SPM headers once per call and reuses the
selected frames' headers, including their individual affines. On the ds000030
sub-50048 3 mm resting-state derivative (61 x 73 x 61, 152 frames), reading 12
evenly spaced frames onto their native grid with an explicit reference and
single-precision output took 1.870 s before and 0.437 s after. These are medians
of three warm, single-threaded MATLAB R2025a calls per version on the same
uncompressed file. Voxel arrays and returned headers matched exactly.
A separate check using compressed input, a half-millimetre reference shift,
linear interpolation and a repeated frame also matched, as did a native-grid
read of all 152 frames without an explicit reference.

## Measured Degree performance

Degree now processes square correlation blocks on and above the diagonal.
Each off-diagonal block contributes row sums to one set of voxels and column
sums to the other. Diagonal blocks contribute once per row and exclude self
connections. Correlation, threshold and distance arrays are bounded by the
square of the block size. Strength sums accumulate in double precision.

The comparison used the ds000030 resting-state derivatives for sub-50048
at 3 mm and 2 mm, the 117 retained frames, and 8,193 evenly spaced entries
in the gray matter voxel list at each resolution. Each time is the median
of three single-threaded MATLAB R2025a calls to the Degree kernel on the
same in-memory data. Loading, preprocessing and writing maps are excluded.
Both versions used a block size of 1,000 and a correlation threshold of 0.2.

| Input grid | Requested maps | Previous (s) | Tiled (s) |
|---|---|---:|---:|
| 3 mm | Positive binary and weighted | 1.026 | 0.511 |
| 2 mm | Positive binary and weighted | 1.004 | 0.485 |
| 3 mm | Three signs, two weights, two distance bins | 5.990 | 3.936 |
| 2 mm | Three signs, two weights, two distance bins | 5.968 | 3.738 |

The distance runs used edges of 0, 40 and infinity in mm and excluded
distances below 5 mm. Binary maps matched exactly. For the single-precision
input time series the largest absolute difference in weighted sums across
all four comparisons was 0.000700. The largest difference divided by
`max(1, abs(previous strength))` was below 0.00000077.

A separate `seecat.run` on the full 3 mm gray matter mask wrote the raw
positive degree and strength maps for all 45,906 voxels. The output grids
and all binary counts matched the previous implementation. After writing
float32 NIfTI, the maximum absolute strength difference was 0.001953125
and the maximum scaled difference was below 0.00000049.

### Reusing positive and negative degree

When all three signs are requested, each absolute map is the sum of the
positive and negative maps for the same weight and distance interval.
Zero correlations contribute to neither count. Requests for absolute
degree alone still use the absolute correlations directly.

A second benchmark compared this change with the tiled implementation
above, using the same 117-frame inputs and 8,193 gray matter voxels.
The implementations ran in alternating order over four trials per input.
Times below are median seconds for three signs, both weights and both
distance intervals. Binary counts and weighted strengths matched exactly
on both inputs. Weighted sums can differ by floating-point rounding on
other inputs because the order of addition changes.

| Input grid | Tiled, three separate passes (s) | Reusing signed maps (s) |
|---|---:|---:|
| 3 mm | 4.724 | 3.195 |
| 2 mm | 4.201 | 3.087 |

A separate end-to-end run on the full 3 mm mask produced six raw NIfTI
maps for 45,906 voxels. All output grids and voxel values matched the
previous tiled kernel after conversion to the output data type.

### Sharing distance masks across output maps

Within a voxel-pair block, Degree applies each distance interval and
minimum distance to the correlation block once, then reuses the resulting
values for the requested signs and weights. Intervals exclude the lower
edge and include the upper edge. A pair exactly at the minimum distance
passes that independent cutoff. A single interval mask is needed at a time.

The benchmark used the same ds000030 inputs, 8,193 gray matter voxels,
117 frames and four alternating single-threaded trials per implementation.
The comparison is against the preceding version with signed-map reuse.
Both methods produced identical binary counts and weighted strengths
for every comparison.

| Grid | Distance edges (mm) | Minimum (mm) | Previous (s) | Shared mask (s) |
|---|---|---:|---:|---:|
| 3 mm | 0, 40, infinity | 5 | 3.047 | 2.455 |
| 2 mm | 0, 40, infinity | 5 | 2.737 | 2.141 |
| 3 mm | 5, 10, 20, 30, 40, 60, 90, infinity | 10 | 8.197 | 6.291 |
| 2 mm | 5, 10, 20, 30, 40, 60, 90, infinity | 10 | 8.231 | 6.134 |

For the default positive maps without distance filtering, the corresponding
times were 0.479 and 0.511 s (3 mm), and 0.502 and 0.493 s (2 mm).

The normal batch pipeline also wrote all twelve raw maps for the full
3 mm mask (45,906 voxels), using the two distance intervals and 5 mm
minimum above. The NIfTI grids and voxel values matched the previous
kernel after conversion to the output data type.

## Group statistics with voxelwise image covariates

Each voxel still gets its own design, coefficient estimates and residual
degrees of freedom. The GLM reuses its design pseudoinverse to check
contrast estimability. For identity error covariance both residual traces
are exactly the number of observations minus the voxel's design rank.
Otherwise the square and traces of the common whitened covariance are
computed once per fit. F tests project into an orthonormal basis of the
tested subspace, so their trace products scale with the contrast rank.
The per-contrast p and Z maps are calculated once using voxel-specific df.

A synthetic benchmark used 96 observations, 768 voxels, three common
design columns, two voxelwise image covariates, one T contrast and one
two-row F contrast. After warming both functions, six single-threaded
MATLAB R2025a trials alternated the order of the old and new kernels.
Times are medians. The input arrays were kept in memory.

| Observation covariance | Previous (s) | Optimized (s) | Speedup |
|---|---:|---:|---:|
| Identity | 0.37714 | 0.09116 | 4.14x |
| AR(1), correlation 0.65 | 0.37244 | 0.11463 | 3.25x |

The coefficient and residual arrays matched exactly. Absolute differences
in T and F statistics were below 3e-14 across both fixtures.

In ds000030, a Statistics batch fit used nine PCC connectivity maps, age,
and one matched weighted Degree map per participant as an image covariate.
The age T test and joint age/degree F test covered 45,763 voxels. All 12
NIfTI outputs, including the FDR labels and analysis mask, matched the
preceding implementation voxel for voxel. Neither contrast had surviving
FDR voxels in this fixture. Independently, the existing SPM25 two-sample
comparison (age covariate, no image covariate) matched the residual df of
6 and the cluster peak coordinates. The largest absolute T-map difference
from SPM was 8.29e-7.

## Where the time goes

| Module | Main cost | Parallel now | Room |
|---|---|---|---|
| Degree | thresholding and summing the voxel x voxel correlation matrix, block by block (`+conn/degree.m`) | over runs (parfor, threads shared per worker); BLAS multithreaded | upper-triangle and distance-mask reuse implemented; see measured R2025a timings above |
| Statistics, TFCE | ~100 connected-component labellings (`spm_bwlabel`) per permutation and contrast (`+stat/tfce.m`, `+stat/permutation.m`) | over permutations | large |
| Statistics with image covariates | voxel-specific designs, ranks and pseudoinverses (`+stat/glm.m`, `traces`, F contrast) | none | large, exact |
| Gradients | `R*R'` (n^3), `acos` over n^2, `eigs` (`+gradient/embed.m`) | over runs; single precision above 8000 nodes | medium (GPU) |
| Preprocessing | inside SPM (realign, segment, normalise) | over units, memory-aware worker count | small |
| .nii.gz I/O | MATLAB `gzip`/`gunzip` are single-threaded | none | medium for large 4D files |

Not worth the effort: Seed FC (one seeds x voxels product), denoising
(blocked and vectorised), ComBat, QC.

## Tier 1: same results, no new dependency, low risk

1. Degree
   - Upper-triangular block traversal is implemented and measured above.
   - Reuse of the signed maps for absolute degree is implemented and measured above.
   - Shared distance masks across signs and weights are implemented and measured above.
   - Optional: single-precision correlations, with the pairs within +-1e-5
     of the threshold recomputed in double, so binary counts stay identical.
2. Image covariates in statistics
   - Shared covariance moments, reduced F contrasts and exact identity-covariance residual traces are implemented and measured above.
   - The rank check runs twice (`stat/run_unit` and `glm`): once is enough.
   - Investigate batching voxel-specific pseudoinverses with `pagemtimes` / `pagesvd` where supported.
3. I/O
   - Keep intermediate files uncompressed; gzip only the published outputs.
   - Lower compression level, or `pigz` when found (optional, fallback as now).

## Tier 2: optional GPU (Parallel Computing Toolbox + NVIDIA)

Detect with `canUseGPU`, fall back to the CPU. One worker per GPU (workers
sharing one card compete). No GPU support in MATLAB on Apple Silicon.

- Degree: move the series (T x V single, ~160 MB at 2 mm) to the GPU once;
  per block correlate, threshold and sum there (fused `arrayfun`), return
  only V x K sums. Estimate >10x over 64 CPU cores at 2 mm (~200k voxels).
- Gradients: `R*R'` and `acos` on the GPU in single (already single above
  8000 nodes, so no new loss). `eigs` stays on the CPU.

## Tier 3: TFCE, optional (changes the method or adds maintenance)

- Tail approximation (Winkler et al. 2016, in PALM): a few hundred
  permutations, generalised Pareto fit to the tail of the max distribution;
  recommended there for FWE, up to ~100x faster. Approximate p values: offer
  as a "fast" option, default stays full permutation.
- Union-find TFCE in one sweep (eTFCE preprint 2026: ~50 % faster; pytfce's
  Python version slower). Real gains need a C MEX built per platform, which
  conflicts with "SPM only"; not recommended.
- Small exact gains: label each level only within the bounding box of its
  supra-threshold voxels; compute the GLM statistic of many permutations in
  one GEMM.

## Order

0. Time the current version on public test data at 3 mm and 2 mm: Degree,
   Gradients, TFCE statistics (the logs already print "degree: ... in X s",
   "gradients of ... in X s", "TFCE: ... s").
1. Tier 1, checked by the unit tests (results must not change).
2. Tier 2 and the TFCE fast option, as options; defaults unchanged.

## Sources

- Winkler et al. 2016, Faster permutation inference in brain imaging, NeuroImage 141: https://pmc.ncbi.nlm.nih.gov/articles/PMC5035139/
- PALM faster inference: https://fsl.fmrib.ox.ac.uk/fsl/docs/statistics/palm/faster_inference.html
- Craddock & Clark 2016, optimized voxel-wise degree centrality in AFNI: https://www.biorxiv.org/content/10.1101/067702.full.pdf
- Wang et al. 2013, CPU-GPU voxel-wise connectome, PLOS ONE: https://ideas.repec.org/a/plo/pone00/0062789.html
- Eklund et al. 2014, BROCCOLI: https://pmc.ncbi.nlm.nih.gov/articles/PMC3953750/
- eTFCE preprint: https://arxiv.org/html/2603.03004v1 ; hybrid eTFCE-GRF: https://arxiv.org/abs/2603.11344 ; pytfce: https://pypi.org/project/pytfce/
- MATLAB GPU functions: https://blogs.mathworks.com/matlab/?p=2750 ; eigs on GPU: https://au.mathworks.com/matlabcentral/answers/572377-accelerate-eigs-with-gpu

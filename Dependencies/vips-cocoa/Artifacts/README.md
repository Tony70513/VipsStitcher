# vips.xcframework artifact

This directory intentionally does not contain `vips.xcframework` in the repository.

The GitHub Actions workflow runs `ci/build-vips-no-fftw.sh` first. That script:

1. clones `TimOliver/vips-cocoa` at tag `v8.18.0` (commit `987c467028a20f4813523f6c821a037adc1f8ae0`);
2. patches the build to produce only the iOS arm64 device slice;
3. disables FFTW and HEIF/AVIF in the libvips build;
4. verifies that `libvips.a` contains no `fftw_`, `heif_`, or `dav1d_` symbols;
5. copies `vips.xcframework` here.

Until that build has run, SwiftPM cannot resolve this local package. This is expected;
stage 2 has not executed GitHub Actions yet.

function build_mex()
%BUILD_MEX Build the zstd, blosc, and pcodec MEX codecs into +zarr/+internal.
%   Links against Homebrew (macOS) or system libzstd / libblosc. Static
%   libraries are preferred when present so the binaries are relocatable.
%
%   The pcodec codec links the static cpcodec library, built with Rust's
%   cargo from the pco_c crate of https://github.com/pcodec/pcodec (see
%   .github/actions/native-libs). It is optional: when the library is not
%   found, the pcodec MEX is skipped with a warning and every other codec
%   still builds.

root = fileparts(fileparts(mfilename('fullpath')));
outDir = fullfile(root, '+zarr', '+internal');
srcDir = fullfile(root, 'mex');

% Library prefix resolution: ZARR_MATLAB_LIBS env var wins (a prefix with
% lib/ and include/ containing arch-matched static libs), then Homebrew.
override = string(getenv("ZARR_MATLAB_LIBS"));
if strlength(override) > 0
    zstdPrefix = override;
    bloscPrefix = override;
    pcodecPrefix = override;
else
    zstdPrefix = firstExisting(["/opt/homebrew/opt/zstd", "/usr/local/opt/zstd", "/usr"]);
    bloscPrefix = firstExisting(["/opt/homebrew/opt/c-blosc", "/usr/local/opt/c-blosc", "/usr"]);
    pcodecPrefix = string(getenv("ZARR_MATLAB_PCODEC"));
end

buildOne(fullfile(srcDir, 'zstd_mex.c'), outDir, zstdPrefix, "zstd");
buildOne(fullfile(srcDir, 'blosc_mex.c'), outDir, bloscPrefix, "blosc");
if strlength(pcodecPrefix) > 0 && strlength(staticLibIn(pcodecPrefix, "cpcodec")) > 0
    buildOne(fullfile(srcDir, 'pcodec_mex.c'), outDir, pcodecPrefix, "cpcodec", ...
        rustSystemLibs());
else
    warning("zarr:BuildWarning", ...
        "Skipping the pcodec MEX: no static libcpcodec found. Set " + ...
        "ZARR_MATLAB_PCODEC (or ZARR_MATLAB_LIBS) to a prefix with " + ...
        "lib/ and include/ holding the pco_c build.");
end
mex('-silent', fullfile(srcDir, 'crc32c_mex.c'), '-outdir', char(outDir), ...
    '-output', 'crc32c_mex');
fprintf('MEX codecs built into %s\n', outDir);
end

function buildOne(src, outDir, prefix, libname, extraLibs)
if nargin < 5, extraLibs = {}; end
inc = "-I" + fullfile(prefix, "include");
% Prefer a static library (relocatable binary); names vary by platform.
staticLib = staticLibIn(prefix, libname);
if strlength(staticLib) > 0
    linkArgs = {char(staticLib)};
else
    linkArgs = {char("-L" + fullfile(prefix, "lib")), char("-l" + libname)};
end
[~, name] = fileparts(src);
mex('-silent', char(inc), char(src), linkArgs{:}, extraLibs{:}, ...
    '-outdir', char(outDir), '-output', name);
end

function staticLib = staticLibIn(prefix, libname)
staticLib = "";
for d = [fullfile(prefix, "lib"), fullfile(prefix, "lib64")]
    for c = ["lib" + libname + ".a", libname + "_static.lib", ...
             "lib" + libname + ".lib", libname + ".lib"]
        if isfile(fullfile(d, c))
            staticLib = fullfile(d, c);
            return
        end
    end
end
end

function libs = rustSystemLibs()
% System libraries a Rust static library needs (what
% `cargo rustc -- --print native-static-libs` reports for each target).
if ispc
    libs = {'-lkernel32', '-ladvapi32', '-lntdll', '-luserenv', '-lws2_32', ...
            '-ldbghelp', '-lbcrypt', '-lsynchronization'};
elseif ismac
    libs = {'-liconv'};
else
    libs = {'-lpthread', '-ldl', '-lm'};
end
end

function p = firstExisting(candidates)
for c = candidates
    if isfolder(c)
        p = c;
        return
    end
end
error("zarr:BuildError", "None of the library prefixes exist: %s", strjoin(candidates, ", "));
end

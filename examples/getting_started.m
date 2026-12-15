%[text] # Getting Started with Zarr v3
%[text] Zarr stores an N-dimensional array as a grid of chunks, each compressed and stored as its own object, so a program reads only the chunks that a selection touches. The `zarr` namespace reads and writes Zarr v3 stores that are byte-compatible with zarr-python. This script walks through:
%[text] - creating, writing and reading a compressed array
%[text] - groups and the hierarchy of a store
%[text] - sharding, variable-length strings and resizing
%[text] - consolidated metadata \
%%
%[text] ## Create a compressed array
%[text] A local store is a folder, and each chunk is a file inside it. `zarr.create` writes the array metadata (`zarr.json`) and returns a `zarr.Array`. This array has 720 x 1440 single-precision values in chunks of 180 x 360, compressed with zstd level 3.
root = fullfile(tempdir, "getting_started.zarr");
if isfolder(root)
    rmdir(root, "s");
end
z = zarr.create(root, [720 1440], "single", ...
    Path="temperature", ...
    ChunkShape=[180 360], ...
    Codecs={zarr.codecs.ZstdCodec(3)}, ...
    FillValue=single(NaN), ...
    DimensionNames=["lat" "lon"], ...
    Attributes=struct(units="degC", source="getting_started"))
%%
%[text] ## Write and read with MATLAB indexing
%[text] Indexing a `zarr.Array` reads and writes the store. Writing the whole array encodes all 16 chunks; reading `z(1:10, end-9:end)` decodes only the one chunk that holds those values, and assigning one element rewrites only its chunk.
z(:, :) = single(20 + 5*randn(720, 1440));
block = z(1:10, end-9:end);
size(block)
z(1, 1) = single(-40);
z(1, 1)
%%
%[text] ## Read a region and plot it
%[text] A read returns an ordinary MATLAB array, here the first chunk row of the array.
region = z(1:180, :);
imagesc(region)
axis image
colorbar
title("temperature(1:180, :)")
%%
%[text] ## Reopen and inspect
%[text] `zarr.open` reads the metadata again. The attributes are a `dictionary`, so a value is looked up with braces, for example `z2.attrs{"units"}`.
z2 = zarr.open(root, Path="temperature");
z2.shape
z2.attrs{"units"}
z2.dimensionNames
%%
%[text] ## Groups and hierarchy
%[text] The root of the store is a group that `zarr.create` made implicitly. A group holds arrays and other groups, and `children` lists them.
g = zarr.open(root);
run1 = g.createGroup("run1");
spikes = run1.createArray("spikes", [1e5 1], "int16", ChunkShape=[16384 1]);
spikes(1:5, 1) = int16([3 1 4 1 5]');
[arrayNames, groupNames] = g.children()
%%
%[text] ## Sharding: many small chunks per stored object
%[text] With `ShardShape`, each stored object holds a grid of independently compressed inner chunks. Here a 2048 x 2048 shard holds 64 inner chunks of 256 x 256, and a read fetches only the byte ranges of the inner chunks it needs.
zs = zarr.create(root, [4096 4096], "uint16", ...
    Path="image", ChunkShape=[256 256], ShardShape=[2048 2048], ...
    Codecs={zarr.codecs.BloscCodec(cname="zstd", shuffle="bitshuffle")});
zs(1:256, 1:256) = uint16(magic(256));
tile = zs(1:4, 1:4)
%%
%[text] ## Variable-length strings
%[text] A `string` array stores text of any length per element, including empty strings.
labels = zarr.create(root, 4, "string", Path="labels");
labels(:) = ["train"; "test"; "validate"; ""];
labels(:)
%%
%[text] ## Grow an array
%[text] `resize` changes the shape and `append` adds data along one dimension. Chunks that already exist are not rewritten.
resize(spikes, [2e5 1]);
append(zs, zeros(4096, 512, "uint16"), 2);
spikes.shape
zs.shape
%%
%[text] ## Consolidated metadata
%[text] `zarr.consolidate_metadata` copies the metadata of every node into the root `zarr.json`. Opening the root then needs one read, and listing children or looking up a node is answered from memory, which matters for stores served over HTTP.
zarr.consolidate_metadata(root);
gc = zarr.open(root);
[arrayNames, groupNames] = gc.children()
%%
%[text] ## Open the store in Python
%[text] The store opens unchanged in zarr-python 3: `zarr.open_group(root)["temperature"][:5, :5]` returns the same values, and a Zarr v3 store that zarr-python writes opens here with `zarr.open`.
root

%[appendix]{"version":"1.0"}
%---
%[metadata:view]
%   data: {"layout":"inline"}
%---

classdef TestCodecs < matlab.unittest.TestCase
    %Codec round trips and error handling, straight through the Pipeline.

    properties (TestParameter)
        dtype = {"bool", "int8", "int16", "int32", "int64", "uint8", "uint16", ...
                 "uint32", "uint64", "float16", "float32", "float64", ...
                 "complex64", "complex128"};
        endian = {"little", "big"};
    end

    methods (Static)
        function A = sample(dtype, shape)
            A = interop_pattern(shape, dtype);
        end

        function p = makePipeline(codecs, dtype, shape)
            info = zarr.internal.dtype_info(dtype);
            p = zarr.codecs.Pipeline(codecs, info, shape);
        end
    end

    methods (Test)
        function bytesAllDtypes(tc, dtype, endian)
            shape = [3 5];
            p = tc.makePipeline({zarr.codecs.BytesCodec(endian)}, dtype, shape);
            A = tc.sample(dtype, shape);
            tc.verifyEqual(p.decode(p.encode(A)), A);
        end

        function bytesLengthValidation(tc)
            p = tc.makePipeline({zarr.codecs.BytesCodec()}, "float64", [2 2]);
            tc.verifyError(@() p.decode(zeros(1, 31, 'uint8')), "zarr:CodecError");
        end

        function gzipLevels(tc)
            for level = [0 1 5 9]
                p = tc.makePipeline({zarr.codecs.BytesCodec(), ...
                    zarr.codecs.GzipCodec(level)}, "float64", 100);
                A = tc.sample("float64", 100);
                tc.verifyEqual(p.decode(p.encode(A)), A);
            end
        end

        function crc32cDetectsCorruption(tc)
            p = tc.makePipeline({zarr.codecs.BytesCodec(), ...
                zarr.codecs.Crc32cCodec()}, "int32", 10);
            bytes = p.encode(tc.sample("int32", 10));
            bytes(3) = bytes(3) + 1;
            tc.verifyError(@() p.decode(bytes), "zarr:ChecksumError");
        end

        function transpose3d(tc)
            shape = [3 4 5];
            p = tc.makePipeline({zarr.codecs.TransposeCodec([2 0 1]), ...
                zarr.codecs.BytesCodec()}, "float64", shape);
            A = tc.sample("float64", shape);
            tc.verifyEqual(p.decode(p.encode(A)), A);
        end

        function transposeValidation(tc)
            tc.verifyError(@() zarr.codecs.TransposeCodec([0 2]), "zarr:CodecError");
        end

        function zstdRoundTrip(tc)
            tc.assumeTrue(~isempty(which('zarr.internal.zstd_mex')), 'MEX not built');
            for args = {{}, {19, true}, {-5}}
                p = tc.makePipeline({zarr.codecs.BytesCodec(), ...
                    zarr.codecs.ZstdCodec(args{1}{:})}, "float64", [20 10]);
                A = tc.sample("float64", [20 10]);
                tc.verifyEqual(p.decode(p.encode(A)), A);
            end
        end

        function bloscVariants(tc)
            tc.assumeTrue(~isempty(which('zarr.internal.blosc_mex')), 'MEX not built');
            for cname = ["lz4", "lz4hc", "blosclz", "zstd", "zlib"]
                for shuffle = ["noshuffle", "shuffle", "bitshuffle"]
                    codec = zarr.codecs.BloscCodec(cname=cname, clevel=5, ...
                        shuffle=shuffle, typesize=8);
                    p = tc.makePipeline({zarr.codecs.BytesCodec(), codec}, ...
                        "float64", [10 10]);
                    A = tc.sample("float64", [10 10]);
                    tc.verifyEqual(p.decode(p.encode(A)), A, ...
                        sprintf('%s/%s', cname, shuffle));
                end
            end
        end

        function zlibAndShuffle(tc)
            % zlib framing (RFC 1950), as written by HDF5 deflate / numcodecs
            p = tc.makePipeline({zarr.codecs.BytesCodec(), ...
                zarr.codecs.ShuffleCodec(8), zarr.codecs.ZlibCodec(5)}, ...
                "float64", [10 10]);
            A = tc.sample("float64", [10 10]);
            bytes = p.encode(A);
            tc.verifyEqual(bytes(1), uint8(120), 'zlib magic (0x78)');
            tc.verifyEqual(p.decode(bytes), A);
            % shuffle handles non-multiple trailing bytes (numcodecs behavior)
            sh = zarr.codecs.ShuffleCodec(4);
            raw = uint8(1:11);
            enc = sh.encode(raw);
            tc.verifyEqual(sh.decode(enc), raw);
            tc.verifyEqual(enc(end - 2:end), uint8(9:11), ...
                'trailing partial element unshuffled');
        end

        function pcodecAllDtypes(tc, dtype)
            tc.assumeTrue(~isempty(which('zarr.internal.pcodec_mex')), 'pcodec MEX not built');
            tc.assumeFalse(ismember(dtype, ["bool", "complex64", "complex128"]), ...
                'not a pcodec data type');
            for shape = {[], 17, [6 5], [3 4 2]}
                p = tc.makePipeline({zarr.codecs.PcodecCodec()}, dtype, shape{1});
                A = tc.sample(dtype, shape{1});
                tc.verifyEqual(p.decode(p.encode(A)), A);
            end
        end

        function pcodecOptions(tc)
            tc.assumeTrue(~isempty(which('zarr.internal.pcodec_mex')), 'pcodec MEX not built');
            A = round(1000 * sin((1:4000)' / 40));
            for codec = {zarr.codecs.PcodecCodec(0), zarr.codecs.PcodecCodec(12), ...
                    zarr.codecs.PcodecCodec(8, EqualPagesUpTo=500)}
                p = tc.makePipeline({codec{1}, zarr.codecs.Crc32cCodec()}, "float64", 4000);
                bytes = p.encode(A);
                tc.verifyLessThan(numel(bytes), 8 * 4000 / 2);
                tc.verifyEqual(p.decode(bytes), A);
            end
        end

        function pcodecConfigRoundTrip(tc)
            entry = jsondecode(['{"name":"numcodecs.pcodec","configuration":' ...
                '{"level":3,"mode_spec":"classic","delta_spec":"no_op",' ...
                '"delta_encoding_order":null,"equal_pages_up_to":1000}}']);
            c = zarr.codecs.from_config(entry);
            tc.verifyClass(c, 'zarr.codecs.PcodecCodec');
            tc.verifyEqual(c.configuration(), struct('level', 3, ...
                'mode_spec', "classic", 'delta_spec', "no_op", 'equal_pages_up_to', 1000));
            % Settings the C interface cannot write are refused on encode only.
            p = tc.makePipeline({c}, "int32", 10);
            tc.verifyError(@() p.encode(int32(1:10)'), "zarr:CodecError");
            tc.verifyEqual(zarr.codecs.PcodecCodec().configuration(), struct('level', 8));
        end

        function pcodecRejectsUnsupportedDtypes(tc)
            for dtype = ["bool", "complex64", "string"]
                tc.verifyError(@() tc.makePipeline({zarr.codecs.PcodecCodec()}, dtype, 4), ...
                    "zarr:InvalidCodecs");
            end
        end

        function pcodecRejectsWrongCount(tc)
            tc.assumeTrue(~isempty(which('zarr.internal.pcodec_mex')), 'pcodec MEX not built');
            bytes = tc.makePipeline({zarr.codecs.PcodecCodec()}, "int16", 10).encode(int16(1:10)');
            p = tc.makePipeline({zarr.codecs.PcodecCodec()}, "int16", 12);
            tc.verifyError(@() p.decode(bytes), "zarr:CodecError");
        end

        function shardingPipelineRoundTrip(tc)
            info = zarr.internal.dtype_info("float64");
            sh = zarr.codecs.ShardingCodec([2 3], ...
                Codecs={zarr.codecs.GzipCodec(5)});
            for loc = ["start", "end"]
                sh.indexLocation = loc;
                p = zarr.codecs.Pipeline({sh}, info, [6 6], NaN);
                A = tc.sample("float64", [6 6]);
                tc.verifyEqual(p.decode(p.encode(A)), A);
            end
        end

        function shardingRejectsNonDividingShape(tc)
            info = zarr.internal.dtype_info("float64");
            sh = zarr.codecs.ShardingCodec([4 4]);
            tc.verifyError(@() zarr.codecs.Pipeline({sh}, info, [6 6], 0), ...
                "zarr:InvalidMetadata");
        end

        function pipelineOrderValidation(tc)
            info = zarr.internal.dtype_info("float64");
            % no array->bytes codec
            tc.verifyError(@() zarr.codecs.Pipeline({zarr.codecs.GzipCodec(5)}, ...
                info, [2 2]), "zarr:InvalidMetadata");
            % bytes->bytes before array->bytes
            tc.verifyError(@() zarr.codecs.Pipeline({zarr.codecs.GzipCodec(5), ...
                zarr.codecs.BytesCodec()}, info, [2 2]), "zarr:InvalidMetadata");
        end
    end
end

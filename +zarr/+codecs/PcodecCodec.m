classdef PcodecCodec < zarr.codecs.Codec
    %PCODECCODEC The numcodecs.pcodec array->bytes codec (MEX-backed).
    %   zarr.codecs.PcodecCodec(level)
    %   zarr.codecs.PcodecCodec(level, EqualPagesUpTo=n)
    %
    %   pcodec (pco) losslessly compresses numerical sequences, often far
    %   better than general-purpose compressors on numeric data. It
    %   replaces the bytes serializer, so it is the codec chain's single
    %   array->bytes codec; bytes->bytes codecs may follow it. It matches
    %   the PCodec codec of numcodecs (numcodecs.zarr3.PCodec, or
    %   zarr.codecs.numcodecs.PCodec in zarr-python).
    %
    %   Supported data types: int8-int64, uint8-uint64, float16, float32,
    %   and float64. Chunks are compressed in C order, as zarr-python does.
    %
    %   Any chunk can be read, whatever settings wrote it: a pcodec chunk
    %   describes its own encoding. Writing supports the level and paging
    %   settings. The mode_spec and delta_spec settings must be "auto",
    %   because pcodec's C interface does not expose them yet; opening an
    %   array written with other settings works, but writing to it raises
    %   zarr:CodecError.

    properties (Constant)
        name = "numcodecs.pcodec"
        kind = "array_bytes"
    end

    properties (Constant, Hidden)
        DefaultPageN = 262144
        % zarr data type -> pco type code (PCO_TYPE_* in cpcodec.h).
        TypeCodes = dictionary( ...
            ["uint32" "uint64" "int32" "int64" "float32" "float64" ...
             "uint16" "int16" "float16" "uint8" "int8"], uint8(1:11))
    end

    properties
        level (1,1) double {mustBeInteger, mustBeInRange(level, 0, 12)} = 8
        modeSpec (1,1) string = "auto"
        deltaSpec (1,1) string = "auto"
        pagingSpec (1,1) string = "equal_pages_up_to"
        deltaEncodingOrder double = []   % [] means null (not set)
        equalPagesUpTo (1,1) double {mustBeInteger, mustBePositive} = 262144
    end

    methods
        function obj = PcodecCodec(level, opts)
            arguments
                level = 8
                opts.EqualPagesUpTo = 262144
            end
            obj.level = level;
            obj.equalPagesUpTo = opts.EqualPagesUpTo;
        end

        function cfg = configuration(obj)
            % Only settings that differ from the numcodecs defaults are
            % written, as zarr-python does.
            cfg = struct('level', obj.level);
            if obj.modeSpec ~= "auto", cfg.mode_spec = obj.modeSpec; end
            if obj.deltaSpec ~= "auto", cfg.delta_spec = obj.deltaSpec; end
            if obj.pagingSpec ~= "equal_pages_up_to", cfg.paging_spec = obj.pagingSpec; end
            if ~isempty(obj.deltaEncodingOrder)
                cfg.delta_encoding_order = obj.deltaEncodingOrder;
            end
            if obj.equalPagesUpTo ~= obj.DefaultPageN
                cfg.equal_pages_up_to = obj.equalPagesUpTo;
            end
        end

        function obj = bind(obj, info, ~, ~)
            % Called when a pipeline is built: reject data types pcodec
            % cannot hold before any chunk is read or written.
            zarr.codecs.PcodecCodec.typeCode(info);
        end

        function bytes = encode(obj, A, info, shape)
            if obj.modeSpec ~= "auto" || obj.deltaSpec ~= "auto" || ...
                    ~isempty(obj.deltaEncodingOrder) || obj.pagingSpec ~= "equal_pages_up_to"
                error("zarr:CodecError", ...
                    "Writing pcodec chunks supports only mode_spec ""auto"", " + ...
                    "delta_spec ""auto"", and equal_pages_up_to paging " + ...
                    "(this array has mode_spec ""%s"", delta_spec ""%s""). Reading works.", ...
                    obj.modeSpec, obj.deltaSpec);
            end
            zarr.codecs.PcodecCodec.ensureMex();
            code = zarr.codecs.PcodecCodec.typeCode(info);
            R = numel(shape);
            if R >= 2
                A = permute(A, R:-1:1);  % emit C order
            end
            v = A(:);
            if info.isFloat16
                v = zarr.internal.single2half(single(v));
            else
                v = cast(v, char(info.matlabClass));
            end
            bytes = zarr.internal.pcodec_mex('compress', v, code, ...
                obj.level, obj.equalPagesUpTo);
        end

        function A = decode(~, bytes, info, shape, ~)
            zarr.codecs.PcodecCodec.ensureMex();
            code = zarr.codecs.PcodecCodec.typeCode(info);
            n = prod(shape);  % prod([]) == 1 handles rank 0
            v = zarr.internal.pcodec_mex('decompress', uint8(bytes(:)'), code, n);
            if info.isFloat16
                v = zarr.internal.half2single(v);
            end
            R = numel(shape);
            if R >= 2
                A = permute(reshape(v, flip(reshape(shape, 1, []))), R:-1:1);
            else
                A = v;  % rank 0 -> scalar, rank 1 -> column vector
            end
        end
    end

    methods (Static)
        function obj = fromConfig(cfg)
            obj = zarr.codecs.PcodecCodec();
            if isfield(cfg, 'level'), obj.level = double(cfg.level); end
            if isfield(cfg, 'mode_spec'), obj.modeSpec = string(cfg.mode_spec); end
            if isfield(cfg, 'delta_spec'), obj.deltaSpec = string(cfg.delta_spec); end
            if isfield(cfg, 'paging_spec'), obj.pagingSpec = string(cfg.paging_spec); end
            if isfield(cfg, 'delta_encoding_order') && ~isempty(cfg.delta_encoding_order)
                obj.deltaEncodingOrder = double(cfg.delta_encoding_order);
            end
            if isfield(cfg, 'equal_pages_up_to')
                obj.equalPagesUpTo = double(cfg.equal_pages_up_to);
            end
        end

        function code = typeCode(info)
            t = info.zarrType;
            if ~info.isComplex && ~info.isStructured && ~info.isVlen && ...
                    isKey(zarr.codecs.PcodecCodec.TypeCodes, t)
                code = zarr.codecs.PcodecCodec.TypeCodes(t);
                return
            end
            error("zarr:InvalidCodecs", ...
                "The pcodec codec cannot encode %s data; it supports integer and " + ...
                "float16/float32/float64 types.", t);
        end

        function ensureMex()
            % See ZstdCodec.ensureMex for why only a positive result is cached.
            persistent isBuilt
            if isempty(isBuilt) || ~isBuilt
                isBuilt = ~isempty(which('zarr.internal.pcodec_mex'));
            end
            if ~isBuilt
                error("zarr:MissingMex", ...
                    "The pcodec codec needs the zarr-matlab MEX extension. Build it with tools/build_mex.m (requires libcpcodec).");
            end
        end
    end
end

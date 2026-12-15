classdef (TestTags = {'Interop'}) TestPythonInterop < matlab.unittest.TestCase
    %Bidirectional interop against zarr-python (skipped if no python env).
    %   Uses the project .venv (see CONTRIBUTING.md) or the
    %   ZARR_MATLAB_PYTHON env var.

    properties
        python
        root
    end

    methods (TestClassSetup)
        function findPython(tc)
            tc.root = fileparts(fileparts(mfilename('fullpath')));
            tc.applyFixture(matlab.unittest.fixtures.PathFixture( ...
                fullfile(tc.root, 'tools')));
            candidates = [string(getenv('ZARR_MATLAB_PYTHON')), ...
                fullfile(tc.root, '.venv', 'bin', 'python'), "python3"];
            tc.python = "";
            for c = candidates
                if strlength(c) == 0, continue; end
                % zarr-python renamed the structured data type to "struct"
                % in 3.3 and changed its fields configuration, so an older
                % interpreter would write the legacy form and let these
                % tests pass against the very shape they exist to pin. The
                % version is compared numerically because "3.10" sorts
                % before "3.4" as text.
                probe = "import re,zarr,sys; sys.exit(0 if tuple(" + ...
                    "int(n) for n in re.findall(r'[0-9]+', zarr.__version__)[:2]" + ...
                    ") >= (3,4) else 1)";
                [status, ~] = system("""" + c + """ -c """ + probe + """");
                if status == 0
                    tc.python = c;
                    break
                end
            end
            tc.assumeTrue(strlength(tc.python) > 0, ...
                'zarr-python >= 3.4 not found; skipping interop tests');
        end
    end

    methods (Test)
        function bidirectional(tc)
            [work, cleaner] = makeWorkFolder(); %#ok<ASGLU>
            pyStore = fullfile(work, "py_store");
            mlStore = fullfile(work, "ml_store");

            tc.runPython("interop_write.py", pyStore);
            interop_matlab(char(pyStore), char(mlStore));  % asserts internally
            tc.runPython("interop_verify.py", mlStore);
        end

        function zipAndConsolidated(tc)
            [work, cleaner] = makeWorkFolder(); %#ok<ASGLU>

            tc.runPython("m5_python.py", "write", work);
            m5_check(work);  % asserts internally
            tc.runPython("m5_python.py", "verify", work);
        end
    end

    methods (Access = private)
        function runPython(tc, script, varargin)
            %Run a script in tools/ and assert that it exits with status 0.
            toolsDir = fullfile(tc.root, 'tools');
            quoted = join("""" + [varargin{:}] + """", " ");
            [status, out] = system("cd """ + toolsDir + """ && """ + ...
                tc.python + """ " + script + " " + quoted);
            tc.assertEqual(status, 0, out);
        end
    end
end

function [folder, cleaner] = makeWorkFolder()
%Create a temporary folder that is deleted when CLEANER is cleared.
folder = string(tempname);
mkdir(folder);
cleaner = onCleanup(@() rmdirIf(folder));
end

function rmdirIf(p)
if isfolder(p), rmdir(p, 's'); end
end

classdef TestExamples < matlab.unittest.TestCase
    %Runs examples/getting_started.m from top to bottom.
    %   The script draws a figure. Figures are created hidden while it runs,
    %   and the figures it opened are closed afterwards.

    methods (Test)
        function gettingStartedRunsClean(tc)
            tc.assumeNotEmpty(which("zarr.internal.zstd_mex"), "zstd MEX not built");
            tc.assumeNotEmpty(which("zarr.internal.blosc_mex"), "blosc MEX not built");

            repoRoot = fileparts(fileparts(mfilename("fullpath")));
            scriptFile = fullfile(repoRoot, "examples", "getting_started.m");

            % The script writes its store to this folder.
            storeRoot = fullfile(tempdir, "getting_started.zarr");
            tc.addTeardown(@removeFolder, storeRoot);

            figureVisibility = get(groot, "DefaultFigureVisible");
            set(groot, "DefaultFigureVisible", "off");
            tc.addTeardown(@() set(groot, "DefaultFigureVisible", figureVisibility));
            figuresBefore = findall(groot, "Type", "figure");
            tc.addTeardown(@() closeNewFigures(figuresBefore));

            runScript(scriptFile);
        end
    end
end

function runScript(scriptFile) %#ok<INUSD> evalc reads scriptFile from this workspace
% Run a script in this function's workspace and discard what it displays.
    evalc("run(scriptFile)");
end

function closeNewFigures(figuresBefore)
    figuresNow = findall(groot, "Type", "figure");
    delete(setdiff(figuresNow, figuresBefore));
end

function removeFolder(folder)
    if isfolder(folder)
        rmdir(folder, "s");
    end
end

function plan = buildfile
%BUILDFILE Build plan for zarr-matlab.
%   buildtool stage    copies the files the toolbox ships with into
%                      build/package, the package root in matlab.toml.
%   buildtool package  builds release/zarr-matlab.mltbx from build/package
%                      (R2026b or later).
%
%   The package includes the MEX binaries that are in +zarr/+internal when
%   the stage task runs. tools/build_mex.m builds them for the current
%   platform; the release workflow collects them for every platform.

    plan = buildplan(localfunctions);

    % buildtool skips a task whose inputs and outputs are unchanged since its
    % last run, so the inputs list everything that stageTask copies.
    plan("stage").Inputs = ["+zarr", "examples", "README.md", "LICENSE"];
    plan("stage").Outputs = "build/package";

    % PackageTask exists from R2026b. Adding it only there keeps the other
    % tasks usable in older releases.
    if ~isMATLABReleaseOlderThan("R2026b")
        plan("package") = matlab.buildtool.tasks.PackageTask(Dependencies="stage");
    end
end

function stageTask(context)
% Copy +zarr, examples, README.md and LICENSE into build/package.
    rootFolder = context.Plan.RootFolder;
    packageRoot = fullfile(rootFolder, "build", "package");
    if isfolder(packageRoot)
        rmdir(packageRoot, "s");
    end
    mkdir(packageRoot);
    copyfile(fullfile(rootFolder, "+zarr"), fullfile(packageRoot, "+zarr"));
    copyfile(fullfile(rootFolder, "examples"), fullfile(packageRoot, "examples"));
    copyfile(fullfile(rootFolder, "README.md"), packageRoot);
    copyfile(fullfile(rootFolder, "LICENSE"), packageRoot);
end

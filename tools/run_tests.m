function run_tests(options)
%RUN_TESTS Run the test suite; error (nonzero exit in -batch) on failure.
%   run_tests() runs every test in tests/.
%   run_tests(Tags="Interop") runs only the tests that have one of the tags.
%   run_tests(ExcludeTags="Interop") leaves out the tests that have one of
%   the tags.
%
%   The tag "Interop" marks the round trips with zarr-python. Every run
%   writes a Cobertura coverage report to docs/reports/codecoverage.xml.

arguments
    options.Tags (1,:) string = strings(1, 0)
    options.ExcludeTags (1,:) string = strings(1, 0)
end

import matlab.unittest.TestSuite
import matlab.unittest.TestRunner
import matlab.unittest.plugins.CodeCoveragePlugin
import matlab.unittest.plugins.codecoverage.CoberturaFormat

root = fileparts(fileparts(mfilename('fullpath')));
addpath(root, fullfile(root, 'tools'));

suite = TestSuite.fromFolder(fullfile(root, 'tests'), 'IncludingSubfolders', true);
if ~isempty(options.Tags)
    suite = suite.selectIf(hasAnyTag(options.Tags));
end
if ~isempty(options.ExcludeTags)
    suite = suite.selectIf(~hasAnyTag(options.ExcludeTags));
end
if isempty(suite)
    % An empty suite passes, so a misspelled tag would look like a green run.
    error("zarr:NoTestsSelected", "No test matches the given Tags and ExcludeTags.");
end

runner = TestRunner.withTextOutput();

reportDirectory = fullfile(root, 'docs', 'reports');
if ~isfolder(reportDirectory)
    mkdir(reportDirectory);
end
coverageFile = fullfile(reportDirectory, 'codecoverage.xml');
runner.addPlugin(CodeCoveragePlugin.forFolder(fullfile(root, '+zarr'), ...
    'IncludingSubfolders', true, 'Producing', CoberturaFormat(coverageFile)));

results = runner.run(suite);
disp(table(results));
if any([results.Failed]) || any([results.Incomplete] & ~[results.Passed] & ~arrayfun(@wasSkipped, results))
    error("zarr:TestsFailed", "%d test(s) failed.", nnz([results.Failed]));
end
fprintf('%d passed, %d skipped\n', nnz([results.Passed]), nnz(arrayfun(@wasSkipped, results)));
end

function selector = hasAnyTag(tags)
selector = matlab.unittest.selectors.HasTag(tags(1));
for tag = tags(2:end)
    selector = selector | matlab.unittest.selectors.HasTag(tag);
end
end

function tf = wasSkipped(r)
tf = r.Incomplete && ~r.Failed;
end

function results = run_seecat_tests(profile,pythonExe)
% RUN_SEECAT_TESTS  Run a test profile from any working directory.
%   quick: unit tests that need neither the DICOM QA data nor a desktop
%   unit: all unit tests including the DICOM QA and Analyze UI cases
%   desktop: Analyze/Viewer UI cases and the launcher smoke tests
%   dered: PNG metrics and synthetic training/reuse with the given Python
arguments
    profile (1,1) string {mustBeMember(profile,["quick","unit","desktop","dered"])} = "quick"
    pythonExe (1,1) string = ""
end
testsDir = fileparts(mfilename('fullpath'));
savedPath = path;
restorePath = onCleanup(@() path(savedPath));
addpath(fullfile(fileparts(testsDir),'SeeCAT'));
spmDir = getenv('SEECAT_SPM');
if ~isempty(spmDir), addpath(spmDir); end
results = [];
if profile == "dered"
    assert(isfile(pythonExe),'Specify the DeRed Python executable.');
    pythonExe = seecat.util.canonical_path(char(pythonExe));
    validationDir = fullfile(testsDir,'validation');
    metrics = fullfile(validationDir,'test_dered_metrics.py');
    args = java.util.ArrayList();
    for arg = [string(pythonExe) "-B" string(metrics)]
        args.add(java.lang.String(char(arg)));
    end
    process = java.lang.ProcessBuilder(args);
    log = [tempname '.log'];
    cleanup = onCleanup(@() delete(log));
    process.redirectErrorStream(true);
    process.redirectOutput(java.io.File(log));
    worker = process.start();
    status = worker.waitFor();
    disp(fileread(log));
    assert(status == 0,'DeRed metrics tests failed.');
    addpath(validationDir);
    for storeHashes = [false true]
        validate_dered_training(pythonExe,tempname,storeHashes);
    end
    return
end

suite = testsuite(fullfile(testsDir,'unit'));
names = string({suite.Name});
desktop = ismember(names,["test_site_analysis/testPanelAndViewer", ...
    "test_site_analysis/testPublishedComparisonAndViewer"]);
switch profile
    case "quick"
        suite = suite(~desktop & ~startsWith(names,"test_dicom/"));
    case "desktop"
        suite = suite(desktop);
end
assert(~isempty(suite),'No SeeCAT tests found for the requested profile.');
results = run(suite);
assertSuccess(results);
if profile == "desktop"
    addpath(fullfile(testsDir,'gui'));
    problems = [page_switch() page_drafts()];
    assert(isempty(problems),'%s',strjoin(problems,newline));
end
end

/*
 * Jakefile
 * FreeCoreData for Cappuccino
 *
 *   jake            the release framework, in Build/Release/CoreData
 *   jake debug      the debug framework, in Build/Debug/CoreData
 *   jake test       the tests, under Node
 */

const env = process.env;
const path = require("path");
const childProcess = require("child_process");

const jake = JAKE;
const FileList = jake.FileList;
const task = jake.task;
const CLEAN = jake.CLEAN_AND_CLOBBER.CLEAN;
const CLOBBER = jake.CLEAN_AND_CLOBBER.CLOBBER;
const framework = CAPPUCCINO.Jake.frameworktask.framework;
const utilsFile = ObjectiveJ.utils.file;

// Not CAPP_BUILD: a framework of this name built there before (the retired
// CoreData-Cappuccino's) would be written over.
const buildDir = path.resolve(env["BUILD_PATH"] || "Build");
const configuration = env["CONFIG"] || env["CONFIGURATION"] || env["c"] || "Debug";
const productName = "CoreData";
const buildPath = path.join(buildDir, productName + ".build");

framework (productName, function(frameworkTask)
{
    frameworkTask.setBuildIntermediatesPath(path.join(buildPath, configuration));
    frameworkTask.setBuildPath(path.join(buildDir, configuration));

    frameworkTask.setProductName(productName);
    frameworkTask.setIdentifier("org.freecoredata.CoreData");
    frameworkTask.setVersion("0.1.1");
    frameworkTask.setSummary("FreeCoreData for Cappuccino: Core Data in Objective-J");

    frameworkTask.setSources(new FileList("CoreData/*.j"));
    frameworkTask.setFlattensSources(true);
    frameworkTask.setInfoPlistPath("CoreData/Info.plist");

    if (configuration === "Debug")
        frameworkTask.setCompilerFlags("-DDEBUG -g -S --inline-msg-send");
    else
        frameworkTask.setCompilerFlags("-O2");
});

task ("build", [productName]);

task ("debug", function()
{
    env["CONFIGURATION"] = "Debug";
    jake.subjake(["."], "build", env);
});

task ("release", function()
{
    env["CONFIGURATION"] = "Release";
    jake.subjake(["."], "build", env);
});

task ("default", ["release"]);

task ("test", function()
{
    const tests = new FileList("Tests/*Test.j");
    const command = ["ojtest"].concat(tests.items()).map(utilsFile.enquote).join(" ");

    try
    {
        childProcess.execSync(command, { stdio: "inherit" });
    }
    catch (error)
    {
        process.exit(error.status || 1);
    }
});

CLEAN.include(buildPath);
CLOBBER.include(path.join(buildDir, "Debug", productName))
    .include(path.join(buildDir, "Release", productName));

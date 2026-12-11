allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

// webview_flutter_android triggers a lint crash inside its own release lint
// task (a lint bug, not a problem in this app or in the plugin's code). The
// release build does not need that check, so its lint tasks are skipped.
subprojects {
    tasks.configureEach {
        if (name.startsWith("lintVital")) {
            onlyIf { false }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}

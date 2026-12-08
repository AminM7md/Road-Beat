allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val ntfsGradleBuildRoot = File(System.getProperty("user.home"), ".gradle/road_beat_build")
rootProject.layout.buildDirectory.fileValue(ntfsGradleBuildRoot)

subprojects {
    project.layout.buildDirectory.fileValue(File(ntfsGradleBuildRoot, project.name))
    if (project.name != "app") {
        tasks.matching { it.name == "verifyReleaseResources" }.configureEach {
            enabled = false
        }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}

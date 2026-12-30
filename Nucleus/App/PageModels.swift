import NucleusCore
import SwiftUI

@MainActor
final class PageModels {
    let orphans = OrphansModel()
    let caches = CachesModel()
    let developerCaches = DeveloperCachesModel()
    let projects = ProjectArtifactsModel()
    let largeFiles = LargeFilesModel()
    let toolchains = ToolchainsModel()
    let fonts = FontsModel()
    let duplicates = DuplicatesModel()
    let diskMap = DiskMapModel()
    let launchItems = LaunchItemsModel()
    let aiModels = AIModelsModel()
    let keyboardCleaning = KeyboardCleaningModel()
    let dns = DNSModel()
    let breakdown = ScanModel<StorageBreakdown>(page: .storage(.summary))
    let architectures = ScanModel<[SoftwareArchitecture]>(page: .section(.compatibility))
    let protections = ScanModel<[ProtectionCheck]>(page: .section(.protection))
    let crashes = ScanModel<[CrashingProgram]>(page: .section(.crashes))
    let repositories = ScanModel<[Repository]>(page: .section(.repositories))
    let containers = ScanModel<[ContainerInventory]>(page: .section(.containers))
    let backupFolders = ScanModel<[BackupFolder]>(page: .backups(.exclusions))
    let deviceBackups = ScanModel<[DeviceBackup]>(page: .backups(.devices))
}

extension View {
    func environment(_ state: AppState, _ models: PageModels) -> some View {
        environment(state)
            .environment(state.settings)
            .environment(state.overview)
            .environment(state.metadata)
            .environment(state.archives)
            .environment(models.orphans)
            .environment(models.caches)
            .environment(models.developerCaches)
            .environment(models.projects)
            .environment(models.largeFiles)
            .environment(models.toolchains)
            .environment(models.fonts)
            .environment(models.duplicates)
            .environment(models.diskMap)
            .environment(models.launchItems)
            .environment(models.aiModels)
            .environment(models.keyboardCleaning)
            .environment(models.dns)
            .environment(models.breakdown)
            .environment(models.architectures)
            .environment(models.protections)
            .environment(models.crashes)
            .environment(models.repositories)
            .environment(models.containers)
            .environment(models.backupFolders)
            .environment(models.deviceBackups)
    }
}

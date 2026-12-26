import SwiftData

/// The database of 0.9.2, given a number on 2026-12-25 so that later versions have something to come from. Databases
/// from before it, which lack `moreImages`, open too: checked with the phone's own from 0.9.0.
///
/// To change the models: an optional property, or one with a default value, can simply be added. For anything else
/// (renaming, retyping, a property without a default) copy the present models into `StoreSchemaV1`, make a
/// `StoreSchemaV2` of the new ones, and add the stage between them to `StoreMigrationPlan`. A test opens a database
/// of the first version; it has to go on passing.
enum StoreSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] { [Trip.self, Sighting.self] }
}

enum StoreMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [StoreSchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

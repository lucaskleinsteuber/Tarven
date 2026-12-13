using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Tarven.Server.Data.Migrations
{
    /// <inheritdoc />
    public partial class UniqueProviderCollectionsAndScanSummary : Migration
    {
        private static readonly string[] ProviderCollectionColumns = ["Provider", "ProviderCollectionId"];

        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<string>(
                name: "AddedTitlesJson",
                table: "LibraryScans",
                type: "TEXT",
                maxLength: 16384,
                nullable: true);

            // Merge duplicate provider collections (same Provider + ProviderCollectionId) into the
            // oldest record, transferring members, hand edits, artwork, and missing metadata fields.
            migrationBuilder.Sql("""
                CREATE TEMP TABLE _dup_collections AS
                SELECT d.Id AS DuplicateId,
                       (SELECT k.Id FROM MediaCollections k
                        WHERE k.Provider = d.Provider AND k.ProviderCollectionId = d.ProviderCollectionId
                        ORDER BY k.CreatedAt ASC, k.Id ASC
                        LIMIT 1) AS KeeperId
                FROM MediaCollections d
                WHERE d.Provider IS NOT NULL AND d.ProviderCollectionId IS NOT NULL
                  AND d.Id != (
                      SELECT k.Id FROM MediaCollections k
                      WHERE k.Provider = d.Provider AND k.ProviderCollectionId = d.ProviderCollectionId
                      ORDER BY k.CreatedAt ASC, k.Id ASC
                      LIMIT 1
                  );

                UPDATE MediaCollections
                SET
                    Overview = COALESCE(Overview, (
                        SELECT d.Overview FROM MediaCollections d
                        JOIN _dup_collections map ON map.DuplicateId = d.Id
                        WHERE map.KeeperId = MediaCollections.Id AND d.Overview IS NOT NULL
                        ORDER BY d.CreatedAt ASC, d.Id ASC LIMIT 1
                    )),
                    ProviderPosterPath = COALESCE(ProviderPosterPath, (
                        SELECT d.ProviderPosterPath FROM MediaCollections d
                        JOIN _dup_collections map ON map.DuplicateId = d.Id
                        WHERE map.KeeperId = MediaCollections.Id AND d.ProviderPosterPath IS NOT NULL
                        ORDER BY d.CreatedAt ASC, d.Id ASC LIMIT 1
                    )),
                    ProviderBackdropPath = COALESCE(ProviderBackdropPath, (
                        SELECT d.ProviderBackdropPath FROM MediaCollections d
                        JOIN _dup_collections map ON map.DuplicateId = d.Id
                        WHERE map.KeeperId = MediaCollections.Id AND d.ProviderBackdropPath IS NOT NULL
                        ORDER BY d.CreatedAt ASC, d.Id ASC LIMIT 1
                    )),
                    PosterAssetId = COALESCE(PosterAssetId, (
                        SELECT d.PosterAssetId FROM MediaCollections d
                        JOIN _dup_collections map ON map.DuplicateId = d.Id
                        WHERE map.KeeperId = MediaCollections.Id AND d.PosterAssetId IS NOT NULL
                        ORDER BY d.CreatedAt ASC, d.Id ASC LIMIT 1
                    )),
                    BackdropAssetId = COALESCE(BackdropAssetId, (
                        SELECT d.BackdropAssetId FROM MediaCollections d
                        JOIN _dup_collections map ON map.DuplicateId = d.Id
                        WHERE map.KeeperId = MediaCollections.Id AND d.BackdropAssetId IS NOT NULL
                        ORDER BY d.CreatedAt ASC, d.Id ASC LIMIT 1
                    ))
                WHERE Id IN (SELECT DISTINCT KeeperId FROM _dup_collections);

                UPDATE CollectionArtworkAssets
                SET CollectionId = (
                    SELECT map.KeeperId FROM _dup_collections map
                    WHERE map.DuplicateId = CollectionArtworkAssets.CollectionId
                )
                WHERE CollectionId IN (SELECT DuplicateId FROM _dup_collections);

                DELETE FROM MediaCollectionMembers
                WHERE CollectionId IN (SELECT DuplicateId FROM _dup_collections)
                  AND (
                      EXISTS (
                          SELECT 1
                          FROM MediaCollectionMembers existing
                          JOIN _dup_collections map ON map.DuplicateId = MediaCollectionMembers.CollectionId
                          WHERE existing.CollectionId = map.KeeperId
                            AND existing.MediaItemId = MediaCollectionMembers.MediaItemId
                            AND existing.SeasonNumber IS MediaCollectionMembers.SeasonNumber
                      )
                      OR EXISTS (
                          SELECT 1
                          FROM MediaCollectionMembers earlier
                          JOIN _dup_collections map1 ON map1.DuplicateId = MediaCollectionMembers.CollectionId
                          JOIN _dup_collections map2 ON map2.DuplicateId = earlier.CollectionId
                          WHERE map1.KeeperId = map2.KeeperId
                            AND earlier.MediaItemId = MediaCollectionMembers.MediaItemId
                            AND earlier.SeasonNumber IS MediaCollectionMembers.SeasonNumber
                            AND earlier.Id < MediaCollectionMembers.Id
                      )
                  );

                UPDATE MediaCollectionMembers
                SET CollectionId = (
                    SELECT map.KeeperId FROM _dup_collections map
                    WHERE map.DuplicateId = MediaCollectionMembers.CollectionId
                )
                WHERE CollectionId IN (SELECT DuplicateId FROM _dup_collections);

                DELETE FROM MediaCollectionHandEdits
                WHERE CollectionId IN (SELECT DuplicateId FROM _dup_collections)
                  AND (
                      EXISTS (
                          SELECT 1
                          FROM MediaCollectionHandEdits existing
                          JOIN _dup_collections map ON map.DuplicateId = MediaCollectionHandEdits.CollectionId
                          WHERE existing.CollectionId = map.KeeperId
                            AND existing.MediaItemId = MediaCollectionHandEdits.MediaItemId
                      )
                      OR EXISTS (
                          SELECT 1
                          FROM MediaCollectionHandEdits earlier
                          JOIN _dup_collections map1 ON map1.DuplicateId = MediaCollectionHandEdits.CollectionId
                          JOIN _dup_collections map2 ON map2.DuplicateId = earlier.CollectionId
                          WHERE map1.KeeperId = map2.KeeperId
                            AND earlier.MediaItemId = MediaCollectionHandEdits.MediaItemId
                            AND earlier.Id < MediaCollectionHandEdits.Id
                      )
                  );

                UPDATE MediaCollectionHandEdits
                SET CollectionId = (
                    SELECT map.KeeperId FROM _dup_collections map
                    WHERE map.DuplicateId = MediaCollectionHandEdits.CollectionId
                )
                WHERE CollectionId IN (SELECT DuplicateId FROM _dup_collections);

                DELETE FROM MediaCollections
                WHERE Id IN (SELECT DuplicateId FROM _dup_collections);

                DROP TABLE _dup_collections;

                DELETE FROM MediaCollections
                WHERE Provider = 'local'
                  AND IsManual = 0
                  AND EXISTS (
                      SELECT 1 FROM MediaCollectionMembers m
                      WHERE m.CollectionId = MediaCollections.Id
                  )
                  AND EXISTS (
                      SELECT 1 FROM MediaCollections tmdb
                      WHERE tmdb.Provider = 'tmdb'
                        AND NOT EXISTS (
                            SELECT 1 FROM MediaCollectionMembers lm
                            WHERE lm.CollectionId = MediaCollections.Id
                              AND NOT EXISTS (
                                  SELECT 1 FROM MediaCollectionMembers tm
                                  WHERE tm.CollectionId = tmdb.Id
                                    AND tm.MediaItemId = lm.MediaItemId
                              )
                        )
                  );
                """);

            migrationBuilder.DropIndex(
                name: "IX_MediaCollections_Provider_ProviderCollectionId",
                table: "MediaCollections");

            migrationBuilder.CreateIndex(
                name: "IX_MediaCollections_Provider_ProviderCollectionId",
                table: "MediaCollections",
                columns: ProviderCollectionColumns,
                unique: true,
                filter: "\"Provider\" IS NOT NULL AND \"ProviderCollectionId\" IS NOT NULL");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropIndex(
                name: "IX_MediaCollections_Provider_ProviderCollectionId",
                table: "MediaCollections");

            migrationBuilder.CreateIndex(
                name: "IX_MediaCollections_Provider_ProviderCollectionId",
                table: "MediaCollections",
                columns: ProviderCollectionColumns);

            migrationBuilder.DropColumn(
                name: "AddedTitlesJson",
                table: "LibraryScans");
        }
    }
}

using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Tarven.Server.Data.Migrations
{
    /// <inheritdoc />
    public partial class HandEditedAutomaticCollections : Migration
    {
        private static readonly string[] CollectionAndMediaColumns = ["CollectionId", "MediaItemId"];

        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "MediaCollectionHandEdits",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "TEXT", nullable: false),
                    CollectionId = table.Column<Guid>(type: "TEXT", nullable: false),
                    MediaItemId = table.Column<Guid>(type: "TEXT", nullable: false),
                    Added = table.Column<bool>(type: "INTEGER", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_MediaCollectionHandEdits", x => x.Id);
                    table.ForeignKey(
                        name: "FK_MediaCollectionHandEdits_MediaCollections_CollectionId",
                        column: x => x.CollectionId,
                        principalTable: "MediaCollections",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "FK_MediaCollectionHandEdits_MediaItems_MediaItemId",
                        column: x => x.MediaItemId,
                        principalTable: "MediaItems",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateIndex(
                name: "IX_MediaCollectionHandEdits_CollectionId_MediaItemId",
                table: "MediaCollectionHandEdits",
                columns: CollectionAndMediaColumns,
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_MediaCollectionHandEdits_MediaItemId",
                table: "MediaCollectionHandEdits",
                column: "MediaItemId");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "MediaCollectionHandEdits");
        }
    }
}

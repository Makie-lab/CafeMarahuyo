using CafeMarahuyo.Shared.Data;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace CafeMarahuyo.Shared.Migrations.PosDb
{
    /// <summary>
    /// Installs the database objects of the whole system (inventory + POS):
    ///   01_constraints.sql        DEFAULT, CHECK, UNIQUE and FOREIGN KEY constraints
    ///   02_views.sql              13 views used for lists, reports and dashboards
    ///   03_stored_procedures.sql  25 stored procedures used for every insert, update and delete
    /// EF Core splits each file into batches at the GO lines and runs them in order.
    /// It lives in the POS context because Program.cs migrates the inventory context first,
    /// so all tables of both modules already exist when this migration runs.
    /// </summary>
    public partial class AddConstraintsViewsAndProcedures : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.Sql(SqlScripts.Load("01_constraints.sql"));
            migrationBuilder.Sql(SqlScripts.Load("02_views.sql"));
            migrationBuilder.Sql(SqlScripts.Load("03_stored_procedures.sql"));
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.Sql(SqlScripts.Load("99_drop_objects.sql"));
        }
    }
}

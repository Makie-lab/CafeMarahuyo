using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Storage;

namespace CafeMarahuyo.Shared.Data
{
    /// <summary>
    /// Runs a PostgreSQL stored procedure:  CALL sp_name(@p0, @p1, ...)
    /// The values are sent as parameters (never pasted into the SQL text), so this is safe from SQL injection.
    /// If the procedure has INOUT parameters, their values are returned by name, for example result["p_item_id"].
    /// If the procedure raises an error, a PostgresException is thrown (see PostgresExceptionFilter in the API).
    /// </summary>
    public static class StoredProcedures
    {
        private static readonly Regex ValidName = new("^sp_[a-z_]+$", RegexOptions.Compiled);

        public static async Task<Dictionary<string, object?>> CallAsync(this DbContext db, string procedureName, params object?[] args)
        {
            if (!ValidName.IsMatch(procedureName))
                throw new ArgumentException($"Invalid stored procedure name: {procedureName}");

            await db.Database.OpenConnectionAsync();
            try
            {
                await using var command = db.Database.GetDbConnection().CreateCommand();
                command.Transaction = db.Database.CurrentTransaction?.GetDbTransaction();
                command.CommandText = $"CALL {procedureName}({string.Join(", ", args.Select((_, i) => "@p" + i))})";

                for (int i = 0; i < args.Length; i++)
                {
                    var parameter = command.CreateParameter();
                    parameter.ParameterName = "p" + i;
                    parameter.Value = args[i] ?? DBNull.Value;
                    command.Parameters.Add(parameter);
                }

                var outputs = new Dictionary<string, object?>();
                await using var reader = await command.ExecuteReaderAsync();
                if (await reader.ReadAsync())
                {
                    for (int i = 0; i < reader.FieldCount; i++)
                        outputs[reader.GetName(i)] = reader.IsDBNull(i) ? null : reader.GetValue(i);
                }
                return outputs;
            }
            finally
            {
                await db.Database.CloseConnectionAsync();
            }
        }
    }
}

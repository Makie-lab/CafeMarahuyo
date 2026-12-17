using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Data;
using System.Linq;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Storage;

namespace CafeMarahuyo.Shared.Data
{
    /// <summary>
    /// Runs a SQL Server stored procedure:  EXEC usp_name @p_first = value1, @p_second = value2, ...
    /// The values are given in the same order as the procedure's parameters. They are sent as
    /// parameters (never pasted into the SQL text), so this is safe from SQL injection.
    /// OUTPUT parameters are returned by name, for example result["p_item_id"].
    /// If the procedure THROWs an error, a SqlException is thrown (see SqlServerExceptionFilter in the API).
    /// </summary>
    public static class StoredProcedures
    {
        private static readonly Regex ValidName = new("^usp_[a-z_]+$", RegexOptions.Compiled);

        // The parameter list of each procedure (name, type, OUTPUT or not), read once from SQL Server.
        private static readonly ConcurrentDictionary<string, SqlParameter[]> ParameterCache = new();

        public static async Task<Dictionary<string, object?>> CallAsync(this DbContext db, string procedureName, params object?[] args)
        {
            if (!ValidName.IsMatch(procedureName))
                throw new ArgumentException($"Invalid stored procedure name: {procedureName}");

            await db.Database.OpenConnectionAsync();
            try
            {
                var connection = (SqlConnection)db.Database.GetDbConnection();
                var transaction = db.Database.CurrentTransaction?.GetDbTransaction() as SqlTransaction;

                await using var command = new SqlCommand("dbo." + procedureName, connection, transaction)
                {
                    CommandType = CommandType.StoredProcedure
                };

                var parameters = GetParameters(command);
                if (args.Length > parameters.Length)
                    throw new ArgumentException($"{procedureName} has {parameters.Length} parameters, but {args.Length} values were given.");

                // Fill in the values in the same order as the parameters (missing values are NULL).
                for (int i = 0; i < parameters.Length; i++)
                {
                    parameters[i].Value = i < args.Length && args[i] != null ? args[i] : DBNull.Value;
                    command.Parameters.Add(parameters[i]);
                }

                await command.ExecuteNonQueryAsync();

                var outputs = new Dictionary<string, object?>();
                foreach (var p in parameters.Where(p => p.Direction == ParameterDirection.InputOutput))
                    outputs[p.ParameterName.TrimStart('@')] = p.Value == DBNull.Value ? null : p.Value;
                return outputs;
            }
            finally
            {
                await db.Database.CloseConnectionAsync();
            }
        }

        // Asks SQL Server for the procedure's parameters once (SqlCommandBuilder.DeriveParameters),
        // then hands out fresh copies so every call has its own parameter objects.
        private static SqlParameter[] GetParameters(SqlCommand command)
        {
            var template = ParameterCache.GetOrAdd(command.CommandText, _ =>
            {
                SqlCommandBuilder.DeriveParameters(command);
                var list = command.Parameters.Cast<SqlParameter>()
                    .Where(p => p.Direction != ParameterDirection.ReturnValue)
                    .ToArray();
                command.Parameters.Clear();
                return list;
            });
            return template.Select(p => (SqlParameter)((ICloneable)p).Clone()).ToArray();
        }
    }
}

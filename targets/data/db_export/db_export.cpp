#include <tle/db_export/db_export.hpp>
#include <tle/item_proto/item_proto.pb.h>
#include <jring/jring.hpp>
#include <fstream>
#include <sstream>

namespace tle::db_export {

    auto format_database_snapshot(
        const std::filesystem::path& db_path
    ) noexcept -> std::optional<std::string> {
        if (db_path.empty()) {
            jring::log(jring::severity::warning, jring::message{"database path is empty"});
            return std::nullopt;
        }
        try {
            std::ifstream input(db_path.string(), std::ios::in | std::ios::binary);
            if (!input.is_open()) {
                jring::log(
                    jring::severity::warning,
                    jring::message{"failed to open database file: " + db_path.string()}
                );
                return std::nullopt;
            }

            ItemDatabase database;
            if (!database.ParseFromIstream(&input)) {
                throw jring::catalog_exception(
                    k_catalog.k_export_failed,
                    "failed to parse protobuf database: " + db_path.string()
                );
            }

            return format_item_records(database.items());
        } catch (...) {
            (void)jring::catch_boundary_exception(k_catalog);
            return std::nullopt;
        }
    }

} // namespace tle::db_export

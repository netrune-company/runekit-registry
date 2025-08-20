local case = require("case");
local utils = require("utils");

local type_mappings = {
    ["string"] = {
        ["default"] = "String",
        ["uuid"] = "uuid::Uuid",
        ["date-time"] = "chrono::DateTime",
    },
    ["integer"] = {
        ["default"] = "i32",
        ["int32"] = "i32",
        ["int64"] = "i64"
    },
    ["boolean"] = {
        ["default"] = "bool"
    }
};

function to_rust_type(type, format)
    local formats = type_mappings[type];

    if not formats then
        return type;
    end

    if not format then
        return formats["default"];
    end

    return formats[format];
end

function schema_to_type(schema)
    local schema_type = schema["type"];
    local schema_format = schema["format"];
    local schema_ref = schema["$ref"];

    if schema_type then
        if schema_type == "array" then
            return "Vec<" .. schema_to_type(schema.items)  .. ">";
        end

        return to_rust_type(schema_type, schema_format);
    elseif schema_ref then
        local segments = utils.split(schema_ref, '/');

        return case.pascal(segments[#segments]);
    end
end

function contains(tbl, value)
    for _, v in ipairs(tbl) do
        if v == value then
            return true
        end
    end
    return false
end

-- ENDPOINTS --
local endpoints = {};
for path, methods in pairs(source.paths) do
    for method, operation in pairs(methods) do
        local endpoint = {};

        endpoint["path"] = path;
        endpoint["method"] = method;
        endpoint["operation"] = case.snake(operation.operationId);
        endpoint["model"] = case.pascal(operation.operationId);

        -- RESPONSE --
        local response = operation.responses["200"] or operation.responses["201"];
        if response and response.content and response.content["application/json"] then
            local content = response.content["application/json"];
            endpoint["response"] = {
                ["media"] = "json",
                ["type"] = schema_to_type(content.schema)
            }
        end

        -- PARAMETERS --
        if operation.parameters then
            local path_parameters = {};
            local query_parameters = {};
            for i, parameter_info in ipairs(operation.parameters) do
                local parameter = {};

                parameter["name"] = case.snake(parameter_info.name);
                parameter["type"] = schema_to_type(parameter_info.schema);
                if not parameter_info["required"] then
                    parameter["type"] = "Option<" .. parameter["type"] .. ">";
                end

                if parameter_info["in"] == "path" then
                    table.insert(path_parameters, parameter);
                elseif parameter_info["in"] == "query" then
                    table.insert(query_parameters, parameter);
                end
            end

            endpoint["path_params"] = path_parameters;
            endpoint["query_params"] = query_parameters;
        end

        table.insert(endpoints, endpoint);
    end
end

-- SCHEMAS --
local schemas = {};
for name, schema_info in pairs(source.components.schemas) do
    local schema = {};

    schema["name"] = case.pascal(name);

    -- PROPERTIES --
    local properties = {};
    for property_name, property_schema in pairs(schema_info.properties) do
        local property = {};

        property["field"] = case.snake(property_name);
        property["type"] = schema_to_type(property_schema);
        if not schema_info.required or not contains(schema_info.required, property_name) then
            property["type"] = "Option<" .. property["type"] .. ">";
        end

        table.insert(properties, property);
    end
    schema["properties"] = properties;

    table.insert(schemas, schema);
end

return {
    endpoints = endpoints,
    schemas = schemas
}

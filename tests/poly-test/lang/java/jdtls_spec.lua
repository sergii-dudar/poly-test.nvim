local helper = require("reef.spec_helper")

describe("poly-test.lang.java.jdtls", function()
    local jdtls
    local used -- names of the clients whose requests ran

    --- A fake jdtls client: AbstractTest <- MiddleTest (abstract) <- LeafTest, and AbstractTest <- DirectTest.
    local function client(name)
        local subtypes = {
            AbstractTest = {
                { name = "MiddleTest", detail = "com.acme" },
                { name = "DirectTest", detail = "com.acme" },
            },
            MiddleTest = { { name = "LeafTest", detail = "com.acme.deep" } },
        }
        return {
            request = {
                workspace_symbol = function()
                    table.insert(used, name)
                    return nil,
                        {
                            {
                                fqn = "com.acme.AbstractTest",
                                location = { uri = "file:///A.java", range = { start = { line = 1, character = 0 } } },
                            },
                        }
                end,
                textDocument_prepareTypeHierarchy = function()
                    return nil, { { name = "AbstractTest", detail = "com.acme" } }
                end,
                typeHierarchy_subtypes = function(params)
                    return nil, subtypes[params.item.name] or {}
                end,
            },
        }
    end

    before_each(function()
        helper.reset_vim()
        used = {}
        local buffer_client, other_client = client("buffer"), client("other")
        helper.stub_module("nio", {
            lsp = {
                get_clients = function(filter)
                    if filter.bufnr then
                        return { buffer_client }
                    end
                    return { other_client, buffer_client }
                end,
            },
        })
        helper.stub_module("reef.java.jdtls", {
            symbol_fqn = function(symbol)
                return symbol.fqn
            end,
        })
        jdtls = helper.reload("poly-test.lang.java.jdtls")
    end)

    after_each(function()
        helper.clear_stub_modules({ "nio", "reef.java.jdtls", "poly-test.lang.java.jdtls" })
    end)

    it("finds all subtypes of an abstract class, also below an abstract subclass", function()
        -- when
        local implementations = jdtls.jdt_find_implementations_nio("com.acme.AbstractTest")

        -- then
        assert.are.same({ "com.acme.MiddleTest", "com.acme.DirectTest", "com.acme.deep.LeafTest" }, implementations)
    end)

    it("asks the jdtls client of the current buffer when several projects are open", function()
        -- when
        jdtls.jdt_find_implementations_nio("com.acme.AbstractTest")

        -- then
        assert.are.same({ "buffer" }, used)
    end)
end)

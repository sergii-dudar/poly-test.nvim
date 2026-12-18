#!/usr/bin/env bash
# Render the demo GIF with VHS (https://github.com/charmbracelet/vhs).
#
#   demo/render.sh               renders each tape of this folder
#   demo/render.sh demo.tape     renders one tape
#
# A tape runs the Neovim of this machine with its real config, jdtls and poly-test.nvim. The demo
# project is a throwaway Maven project with six JUnit tests, built again for each tape: one test
# fails, and the tape corrects it. JUnit Jupiter must be in the local Maven repository (`mvn test`
# in the project gets it), and the config must set the JUnit console launcher (option `junit_jar`).
# The project path shows in the Trouble list of the demo, so keep it short: set DEMO_PROJECT to
# change it (the folder name must be `acme-shop`).
#
# The demo editor keeps its state (session, undo files, logs) in a folder of its own next to the
# project, so the demo leaves nothing in the state of the real editor.
set -euo pipefail

demo_dir="$(cd "$(dirname "$0")" && pwd)"
export DEMO_PROJECT="${DEMO_PROJECT:-/tmp/acme-shop}"

if ! command -v vhs >/dev/null; then
    echo "vhs is not on PATH" >&2
    exit 1
fi
if [[ "$(basename "$DEMO_PROJECT")" != "acme-shop" ]]; then
    echo "DEMO_PROJECT must end with /acme-shop: the script deletes this folder" >&2
    exit 1
fi

demo_state="$DEMO_PROJECT-state"
data_dir="${XDG_DATA_HOME:-$HOME/.local/share}/nvim"
cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/nvim"

# Write one Java file: the source set (main or test), the last part of the package, the name of the
# type, then its source after the package line.
java_file() {
    local dir="$DEMO_PROJECT/src/$1/java/com/acme/$2"

    mkdir -p "$dir"
    printf 'package com.acme.%s;\n\n%s\n' "$2" "$4" >"$dir/$3.java"
}

# The project: a pom with JUnit, two packages, and three test classes. The second test of
# PriceCalculatorTest expects a wrong value.
build_project() {
    rm -rf "$DEMO_PROJECT" "$demo_state"
    mkdir -p "$DEMO_PROJECT"

    cat >"$DEMO_PROJECT/pom.xml" <<'XML'
<?xml version="1.0" encoding="UTF-8"?>
<project xmlns="http://maven.apache.org/POM/4.0.0"
         xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
         xsi:schemaLocation="http://maven.apache.org/POM/4.0.0 http://maven.apache.org/xsd/maven-4.0.0.xsd">
    <modelVersion>4.0.0</modelVersion>

    <groupId>com.acme</groupId>
    <artifactId>acme-shop</artifactId>
    <version>1.0.0</version>

    <properties>
        <maven.compiler.release>21</maven.compiler.release>
        <project.build.sourceEncoding>UTF-8</project.build.sourceEncoding>
    </properties>

    <dependencies>
        <dependency>
            <groupId>org.junit.jupiter</groupId>
            <artifactId>junit-jupiter</artifactId>
            <version>5.12.2</version>
            <scope>test</scope>
        </dependency>
    </dependencies>

    <build>
        <plugins>
            <plugin>
                <groupId>org.apache.maven.plugins</groupId>
                <artifactId>maven-compiler-plugin</artifactId>
                <version>3.15.0</version>
            </plugin>
        </plugins>
    </build>
</project>
XML

    java_file main order Order 'public record Order(String id, int price, int quantity) {
}'
    java_file main order PriceCalculator 'public class PriceCalculator {

    public int total(int price, int quantity) {
        int total = price * quantity;
        if (quantity >= 10) {
            return total - total / 10;
        }
        return total;
    }
}'
    java_file main order OrderService 'public class OrderService {

    private final PriceCalculator prices = new PriceCalculator();

    public String summary(Order order) {
        int total = prices.total(order.price(), order.quantity());
        return order.id() + ": " + total;
    }
}'
    java_file main pricing Discount 'public record Discount(String code, int percent) {

    public int apply(int price) {
        return price - price * percent / 100;
    }
}'
    java_file test order PriceCalculatorTest 'import static org.junit.jupiter.api.Assertions.assertEquals;

import org.junit.jupiter.api.Test;

class PriceCalculatorTest {

    PriceCalculator prices = new PriceCalculator();

    @Test
    void multipliesThePriceByTheQuantity() {
        int total = prices.total(250, 4);

        assertEquals(1000, total);
    }

    @Test
    void givesTenPercentOffFromTenItems() {
        int total = prices.total(100, 10);

        assertEquals(1000, total);
    }

    @Test
    void costsNothingWithoutItems() {
        int total = prices.total(100, 0);

        assertEquals(0, total);
    }
}'
    java_file test order OrderServiceTest 'import static org.junit.jupiter.api.Assertions.assertEquals;

import org.junit.jupiter.api.Test;

class OrderServiceTest {

    OrderService service = new OrderService();

    @Test
    void writesTheIdAndTheTotal() {
        Order order = new Order("A-1", 300, 2);

        assertEquals("A-1: 600", service.summary(order));
    }
}'
    java_file test pricing DiscountTest 'import static org.junit.jupiter.api.Assertions.assertEquals;

import org.junit.jupiter.api.Test;

class DiscountTest {

    @Test
    void takesItsPercentOffThePrice() {
        Discount discount = new Discount("WINTER", 20);

        assertEquals(800, discount.apply(1000));
    }

    @Test
    void keepsThePriceWithZeroPercent() {
        Discount discount = new Discount("NONE", 0);

        assertEquals(500, discount.apply(500));
    }
}'
}

# Render one tape with a new project, then remove what the editor wrote outside the project.
render_tape() {
    local tape="$1" history_copy file project_path path_hash workspace state_path

    build_project

    # Keep the picker histories of snacks.nvim as they are: keep a copy of the history files and put
    # them back after the render, with their times.
    history_copy="$(mktemp -d)"
    for file in "$data_dir"/snacks/*.history; do
        if [[ -f "$file" ]]; then
            cp -p "$file" "$history_copy/"
        fi
    done

    # Without the tmux variables: a window key of the editor must not reach the tmux session of this
    # shell. With a state folder of its own: see the head of this file.
    (cd "$demo_dir" && env -u TMUX -u TMUX_PANE XDG_STATE_HOME="$demo_state" vhs "$tape")

    for file in "$history_copy"/*.history; do
        if [[ -f "$file" ]]; then
            cp -p "$file" "$data_dir/snacks/"
        fi
    done
    rm -rf "$history_copy"

    # The state folder, and the entry of the Lua loader cache for a file in it (named with the path of
    # the folder as given or with its real path, each `/` as `%2f`).
    if [[ -d "$demo_state" ]]; then
        state_path="$(cd "$demo_state" && pwd -P)"
        rm -f "$cache_dir/luac/${demo_state//\//%2f}%2f"* "$cache_dir/luac/${state_path//\//%2f}%2f"*
        rm -rf "$demo_state"
    fi

    # State that the editor wrote for the demo folder outside its state folder: the list of harpoon
    # (SHA-256 of the path) and the jdtls workspace (the folder name and the first 8 characters of
    # that hash).
    project_path="$(cd "$DEMO_PROJECT" && pwd -P)"
    path_hash="$(printf '%s' "$project_path" | { sha256sum 2>/dev/null || shasum -a 256; } | cut -d' ' -f1)"
    rm -f "$data_dir/harpoon/$path_hash.json"

    # jdtls writes its workspace while it stops: wait for its process, then remove the folder.
    workspace="jdtls/acme-shop-${path_hash:0:8}"
    for _ in {1..30}; do
        pgrep -f "$workspace" >/dev/null || break
        sleep 1
    done
    rm -rf "${cache_dir:?}/$workspace"
}

if [[ $# -gt 0 ]]; then
    tapes=("$@")
else
    tapes=()
    for file in "$demo_dir"/*.tape; do
        tapes+=("$(basename "$file")")
    done
fi

for tape in "${tapes[@]}"; do
    render_tape "$tape"
done

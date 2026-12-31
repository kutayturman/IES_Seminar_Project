# Written by AI completely. Helper script.

proc v4_hex {value} {
    set value [string map {_ "" " " ""} [string trim $value]]
    regsub -nocase {^0x} $value {} value
    if {![regexp {^[0-9a-fA-F]+$} $value]} {
        error "Unexpected hexadecimal value: $value"
    }
    return [expr "0x$value"]
}

proc v4_read_mem {path count} {
    set f [open $path r]
    set data [read $f]
    close $f
    set values {}
    foreach token [regexp -all -inline {\S+} $data] {
        lappend values [v4_hex $token]
    }
    if {[llength $values] != $count} {
        error "Expected $count entries in $path, got [llength $values]"
    }
    return $values
}

proc v4_find_probe {vio name} {
    set matches {}
    foreach p [get_hw_probes -of_objects $vio] {
        if {[string first $name [get_property NAME $p]] >= 0} {
            lappend matches $p
        }
    }
    if {[llength $matches] != 1} {
        error "Expected one VIO probe matching $name, got: $matches"
    }
    return [lindex $matches 0]
}

proc v4_input {probe} {
    return [v4_hex [get_property INPUT_VALUE $probe]]
}

proc validate_fpga_v4 {{graph_dir ""}} {
    set n 1440
    set inf 0x7FFFFFFFFFFFFFFF
    set no_parent 0x7FF
    set expected_cycles 11924

    if {$graph_dir eq ""} {
        set project_dir [get_property DIRECTORY [current_project]]
        set graph_dir [file normalize [file join $project_dir .. .. graphs]]
    }
    puts "Trace files: $graph_dir"
    set expected [v4_read_mem [file join $graph_dir trace_expected.mem] $n]
    set weights  [v4_read_mem [file join $graph_dir trace_weights.mem] $n]
    set degree   [v4_read_mem [file join $graph_dir trace_degree.mem] $n]
    set adj      [v4_read_mem [file join $graph_dir trace_adjacency.mem] [expr {$n * 11}]]
    set seeds    [v4_read_mem [file join $graph_dir trace_seeds.mem] 9]

    set vio [get_hw_vios hw_vio_1]
    if {[llength $vio] != 1} {error "Expected VIO hw_vio_1"}

    foreach name {clk_locked ready busy done_latched completed_cycles vertex_distance vertex_parent vertex_discovered vio_read_vertex} {
        set p($name) [v4_find_probe $vio $name]
    }
    foreach name {completed_cycles vertex_distance vertex_parent vertex_discovered clk_locked ready busy done_latched} {
        set_property INPUT_VALUE_RADIX HEX $p($name)
    }
    set_property OUTPUT_VALUE_RADIX HEX $p(vio_read_vertex)
    refresh_hw_vio $vio
    if {[v4_input $p(clk_locked)] != 1 || [v4_input $p(ready)] != 1 ||
        [v4_input $p(busy)] != 0 || [v4_input $p(done_latched)] != 1} {
        error "Complete a search before running the validator"
    }

    set cycles [v4_input $p(completed_cycles)]
    puts "FPGA cycles: $cycles (expected $expected_cycles)"
    if {$cycles != $expected_cycles} {error "Unexpected cycle count"}

    set output_dir [file normalize [file join $graph_dir .. results]]
    file mkdir $output_dir
    set output [file join $output_dir "fpga_v4_readback_[clock format [clock seconds] -format {%Y%m%d_%H%M%S}]_[clock milliseconds].csv"]
    set f [open $output {WRONLY CREAT EXCL}]
    puts $f "vertex,expected_distance,measured_distance,discovered,parent,cycles,pass"

    set failures 0
    set status [catch {
        for {set v 0} {$v < $n} {incr v} {
            # Change only the read address. Do not write start or reset.
            set_property OUTPUT_VALUE [format %03X $v] $p(vio_read_vertex)
            commit_hw_vio $p(vio_read_vertex)
            after 1
            refresh_hw_vio $vio

            set d [v4_input $p(vertex_distance)]
            set found [v4_input $p(vertex_discovered)]
            set parent [v4_input $p(vertex_parent)]
            set exp [lindex $expected $v]
            set ok [expr {$d == $exp}]

            if {$exp == $inf} {
                if {$found != 0 || $parent != $no_parent} {set ok 0}
            } elseif {$found != 1} {
                set ok 0
            } elseif {[lsearch -exact $seeds $v] >= 0} {
                if {$parent != $no_parent} {set ok 0}
            } elseif {$parent < 0 || $parent >= $n} {
                set ok 0
            } else {
                # A tied shortest path may use any valid predecessor.
                set first [expr {$parent * 11}]
                set last [expr {$first + [lindex $degree $parent] - 1}]
                set pd [lindex $expected $parent]
                if {$last < $first ||
                    [lsearch -exact [lrange $adj $first $last] $v] < 0 ||
                    $pd == $inf || $pd + [lindex $weights $v] != $exp} {
                    set ok 0
                }
            }

            puts $f "$v,$exp,$d,$found,$parent,$cycles,$ok"
            if {!$ok} {
                incr failures
                if {$failures <= 10} {
                    puts "FAIL vertex $v: expected=$exp actual=$d discovered=$found parent=$parent"
                }
            }
            if {($v + 1) % 100 == 0} {
                puts "Checked [expr {$v + 1}]/$n vertices"
                flush $f
            }
        }
        refresh_hw_vio $vio
        if {[v4_input $p(done_latched)] != 1 || [v4_input $p(busy)] != 0 ||
            [v4_input $p(clk_locked)] != 1 || [v4_input $p(completed_cycles)] != $cycles} {
            error "Accelerator status changed during readback"
        }
    } message options]
    close $f
    puts "CSV: $output"
    if {$status} {return -options $options $message}

    if {$failures != 0} {error "FAIL: $failures/$n vertices failed"}
    puts "PASS: $n/$n vertices checked (distance, discovery, valid parent)"
    puts "PASS: $cycles cycles; kernel latency [format %.2f [expr {$cycles / 95.0}]] us"
}

validate_fpga_v4

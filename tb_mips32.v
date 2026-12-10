<CodeBlock language="verilog" editable>
`timescale 1ns/1ps


module tb_mips32;

reg clk;
reg reset;

// Instantiate processor
mips32 uut (
.clk(clk),
.reset(reset)
);

// Generate clock: 10 ns period
always #5 clk = ~clk;

initial begin

clk = 0;
reset = 1;

// Apply reset
#10;
reset = 0;

// Allow processor to execute instructions
#200;

// Display results
$display("R1 = %d", uut.registers[1]);
$display("R2 = %d", uut.registers[2]);
$display("R3 = %d", uut.registers[3]);
$display("R4 = %d", uut.registers[4]);

$display("Memory[0] = %d", uut.data_mem[0]);

// Basic verification
if (uut.registers[3] == 15 &&
uut.registers[4] == 15 &&
uut.data_mem[0] == 15)
$display("TEST PASSED");
else
$display("TEST FAILED");

$finish;
end

endmodule

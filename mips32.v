
`timescale 1ns/1ps

module mips32 (
    input wire clk,
    input wire reset
);

    // =========================================
    // 1. MEMORIES AND REGISTER FILE
    // =========================================

    reg [31:0] PC;
    reg [31:0] instruction_mem [0:255];
    reg [31:0] data_mem [0:255];
    reg [31:0] registers [0:31];

    integer i;

    initial begin
        for (i = 0; i < 256; i = i + 1) begin
            instruction_mem[i] = 32'b0;
            data_mem[i] = 32'b0;
        end

        // Example program
        instruction_mem[0] = 32'h20010005; // ADDI R1,R0,5
        instruction_mem[1] = 32'h2002000A; // ADDI R2,R0,10
        instruction_mem[2] = 32'h00221820; // ADD R3,R1,R2
        instruction_mem[3] = 32'hAC030000; // SW R3,0(R0)
        instruction_mem[4] = 32'h8C040000; // LW R4,0(R0)
    end

    // =========================================
    // 2. IF STAGE - INSTRUCTION FETCH
    // =========================================

    wire [31:0] instruction;
    assign instruction = instruction_mem[PC[9:2]];

    wire [31:0] PC_next;
    assign PC_next = PC + 4;

    // IF/ID pipeline register
    reg [31:0] IF_ID_PC;
    reg [31:0] IF_ID_instruction;

    // =========================================
    // 3. ID STAGE - INSTRUCTION DECODE
    // =========================================

    wire [5:0] opcode = IF_ID_instruction[31:26];
    wire [4:0] rs = IF_ID_instruction[25:21];
    wire [4:0] rt = IF_ID_instruction[20:16];
    wire [4:0] rd = IF_ID_instruction[15:11];
    wire [5:0] funct = IF_ID_instruction[5:0];

    wire [31:0] read_data1 = registers[rs];
    wire [31:0] read_data2 = registers[rt];

    wire [31:0] sign_extended_imm =
        {{16{IF_ID_instruction[15]}},
          IF_ID_instruction[15:0]};

    // Control signals
    reg reg_write;
    reg mem_read;
    reg mem_write;
    reg mem_to_reg;
    reg alu_src;
    reg reg_dst;
    reg branch;
    reg [3:0] alu_control;

    always @(*) begin

        reg_write = 0;
        mem_read = 0;
        mem_write = 0;
        mem_to_reg = 0;
        alu_src = 0;
        reg_dst = 0;
        branch = 0;
        alu_control = 4'b0010; // ADD

        case (opcode)

            6'b000000: begin // R-type
                reg_write = 1;
                reg_dst = 1;

                case (funct)
                    6'b100000: alu_control = 4'b0010; // ADD
                    6'b100010: alu_control = 4'b0110; // SUB
                    6'b100100: alu_control = 4'b0000; // AND
                    6'b100101: alu_control = 4'b0001; // OR
                    6'b101010: alu_control = 4'b0111; // SLT
                    default: begin
                        reg_write = 0;
                    end
                endcase
            end

            6'b001000: begin // ADDI
                reg_write = 1;
                alu_src = 1;
            end

            6'b100011: begin // LW
                reg_write = 1;
                mem_read = 1;
                mem_to_reg = 1;
                alu_src = 1;
            end

            6'b101011: begin // SW
                mem_write = 1;
                alu_src = 1;
            end

            6'b000100: begin // BEQ
                branch = 1;
                alu_control = 4'b0110;
            end

            default: begin
            end

        endcase
    end

    // =========================================
    // 4. ID/EX PIPELINE REGISTER
    // =========================================

    reg [31:0] ID_EX_PC;
    reg [31:0] ID_EX_read1;
    reg [31:0] ID_EX_read2;
    reg [31:0] ID_EX_imm;

    reg [4:0] ID_EX_rs;
    reg [4:0] ID_EX_rt;
    reg [4:0] ID_EX_rd;

    reg ID_EX_reg_write;
    reg ID_EX_mem_read;
    reg ID_EX_mem_write;
    reg ID_EX_mem_to_reg;
    reg ID_EX_alu_src;
    reg ID_EX_reg_dst;
    reg ID_EX_branch;

    reg [3:0] ID_EX_alu_control;

    // =========================================
    // 5. EX STAGE - EXECUTE
    // =========================================

    // Forwarding control
    wire [1:0] forwardA;
    wire [1:0] forwardB;

    // EX/MEM pipeline register declarations
    reg [31:0] EX_MEM_alu_result;
    reg [31:0] EX_MEM_write_data;
    reg [4:0] EX_MEM_write_reg;
    reg EX_MEM_reg_write;
    reg EX_MEM_mem_read;
    reg EX_MEM_mem_write;
    reg EX_MEM_mem_to_reg;
    reg [31:0] EX_MEM_PC_branch;
    reg EX_MEM_branch;
    reg EX_MEM_zero;

    // MEM/WB pipeline register declarations
    reg [31:0] MEM_WB_read_data;
    reg [31:0] MEM_WB_alu_result;
    reg [4:0] MEM_WB_write_reg;
    reg MEM_WB_reg_write;
    reg MEM_WB_mem_to_reg;

    wire [31:0] write_back_data =
        MEM_WB_mem_to_reg ?
        MEM_WB_read_data : MEM_WB_alu_result;

    // Forwarding unit
    assign forwardA =
        (EX_MEM_reg_write &&
         EX_MEM_write_reg != 0 &&
         EX_MEM_write_reg == ID_EX_rs) ? 2'b10 :
        (MEM_WB_reg_write &&
         MEM_WB_write_reg != 0 &&
         MEM_WB_write_reg == ID_EX_rs) ? 2'b01 : 2'b00;

    assign forwardB =
        (EX_MEM_reg_write &&
         EX_MEM_write_reg != 0 &&
         EX_MEM_write_reg == ID_EX_rt) ? 2'b10 :
        (MEM_WB_reg_write &&
         MEM_WB_write_reg != 0 &&
         MEM_WB_write_reg == ID_EX_rt) ? 2'b01 : 2'b00;

    reg [31:0] forwarded_A;
    reg [31:0] forwarded_B;

    always @(*) begin
        case (forwardA)
            2'b10: forwarded_A = EX_MEM_alu_result;
            2'b01: forwarded_A = write_back_data;
            default: forwarded_A = ID_EX_read1;
        endcase

        case (forwardB)
            2'b10: forwarded_B = EX_MEM_alu_result;
            2'b01: forwarded_B = write_back_data;
            default: forwarded_B = ID_EX_read2;
        endcase
    end

    wire [31:0] alu_input_B =
        ID_EX_alu_src ? ID_EX_imm : forwarded_B;

    reg [31:0] alu_result;
    reg zero;

    always @(*) begin
        alu_result = 0;

        case (ID_EX_alu_control)
            4'b0010: alu_result = forwarded_A + alu_input_B;
            4'b0110: alu_result = forwarded_A - alu_input_B;
            4'b0000: alu_result = forwarded_A & alu_input_B;
            4'b0001: alu_result = forwarded_A | alu_input_B;
            4'b0111: alu_result =
                ($signed(forwarded_A) < $signed(alu_input_B))
                ? 32'd1 : 32'd0;
            default: alu_result = 0;
        endcase

        zero = (alu_result == 0);
    end

    wire [4:0] destination_reg =
        ID_EX_reg_dst ? ID_EX_rd : ID_EX_rt;

    wire [31:0] branch_target =
        ID_EX_PC + (ID_EX_imm << 2);

    wire branch_taken = ID_EX_branch && zero;

    // =========================================
    // 6. MEM STAGE - MEMORY ACCESS
    // =========================================

    // Data memory write
    always @(posedge clk) begin
        if (EX_MEM_mem_write)
            data_mem[EX_MEM_alu_result[9:2]]
                <= EX_MEM_write_data;
    end

    // Combinational data memory read
    wire [31:0] memory_read_data =
        data_mem[EX_MEM_alu_result[9:2]];

    // =========================================
    // 7. WB STAGE - WRITE BACK
    // =========================================

    // Register file write
    always @(posedge clk) begin
        if (MEM_WB_reg_write &&
            MEM_WB_write_reg != 0)
            registers[MEM_WB_write_reg] <= write_back_data;
    end

    // =========================================
    // 8. HAZARD DETECTION - LOAD USE STALL
    // =========================================

    wire load_stall =
        ID_EX_mem_read &&
        (ID_EX_rt != 0) &&
        ((ID_EX_rt == rs) || (ID_EX_rt == rt));

    // =========================================
    // 9. PIPELINE CONTROL AND REGISTERS
    // =========================================

    always @(posedge clk or posedge reset) begin

        if (reset) begin

            PC <= 0;

            IF_ID_PC <= 0;
            IF_ID_instruction <= 0;

            ID_EX_PC <= 0;
            ID_EX_read1 <= 0;
            ID_EX_read2 <= 0;
            ID_EX_imm <= 0;
            ID_EX_rs <= 0;
            ID_EX_rt <= 0;
            ID_EX_rd <= 0;

            ID_EX_reg_write <= 0;
            ID_EX_mem_read <= 0;
            ID_EX_mem_write <= 0;
            ID_EX_mem_to_reg <= 0;
            ID_EX_alu_src <= 0;
            ID_EX_reg_dst <= 0;
            ID_EX_branch <= 0;
            ID_EX_alu_control <= 0;

            EX_MEM_alu_result <= 0;
            EX_MEM_write_data <= 0;
            EX_MEM_write_reg <= 0;
            EX_MEM_reg_write <= 0;
            EX_MEM_mem_read <= 0;
            EX_MEM_mem_write <= 0;
            EX_MEM_mem_to_reg <= 0;
            EX_MEM_PC_branch <= 0;
            EX_MEM_branch <= 0;
            EX_MEM_zero <= 0;

            MEM_WB_read_data <= 0;
            MEM_WB_alu_result <= 0;
            MEM_WB_write_reg <= 0;
            MEM_WB_reg_write <= 0;
            MEM_WB_mem_to_reg <= 0;

        end else begin

            // WB stage pipeline register
            MEM_WB_read_data <= memory_read_data;
            MEM_WB_alu_result <= EX_MEM_alu_result;
            MEM_WB_write_reg <= EX_MEM_write_reg;
            MEM_WB_reg_write <= EX_MEM_reg_write;
            MEM_WB_mem_to_reg <= EX_MEM_mem_to_reg;

            // MEM stage pipeline register
            EX_MEM_alu_result <= alu_result;
            EX_MEM_write_data <= forwarded_B;
            EX_MEM_write_reg <= destination_reg;
            EX_MEM_reg_write <= ID_EX_reg_write;
            EX_MEM_mem_read <= ID_EX_mem_read;
            EX_MEM_mem_write <= ID_EX_mem_write;
            EX_MEM_mem_to_reg <= ID_EX_mem_to_reg;
            EX_MEM_PC_branch <= branch_target;
            EX_MEM_branch <= ID_EX_branch;
            EX_MEM_zero <= zero;

            // Branch has priority over stall
            if (branch_taken) begin
                PC <= branch_target;
                IF_ID_instruction <= 0;
                IF_ID_PC <= 0;

                ID_EX_reg_write <= 0;
                ID_EX_mem_read <= 0;
                ID_EX_mem_write <= 0;
                ID_EX_mem_to_reg <= 0;
                ID_EX_branch <= 0;

            end else if (load_stall) begin
                // Hold PC and IF/ID
                PC <= PC;
                IF_ID_instruction <= IF_ID_instruction;
                IF_ID_PC <= IF_ID_PC;

                // Insert bubble in ID/EX
                ID_EX_reg_write <= 0;
                ID_EX_mem_read <= 0;
                ID_EX_mem_write <= 0;
                ID_EX_mem_to_reg <= 0;
                ID_EX_branch <= 0;

            end else begin
                PC <= PC_next;

                IF_ID_instruction <= instruction;
                IF_ID_PC <= PC_next;

                ID_EX_PC <= IF_ID_PC;
                ID_EX_read1 <= read_data1;
                ID_EX_read2 <= read_data2;
                ID_EX_imm <= sign_extended_imm;
                ID_EX_rs <= rs;
                ID_EX_rt <= rt;
                ID_EX_rd <= rd;

                ID_EX_reg_write <= reg_write;
                ID_EX_mem_read <= mem_read;
                ID_EX_mem_write <= mem_write;
                ID_EX_mem_to_reg <= mem_to_reg;
                ID_EX_alu_src <= alu_src;
                ID_EX_reg_dst <= reg_dst;
                ID_EX_branch <= branch;
                ID_EX_alu_control <= alu_control;
            end

        end
    end

endmodule

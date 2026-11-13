module FP_ALU (
    input  logic [15:0] a,
    input  logic [15:0] b,
    output logic [15:0] result,
    output logic V_exp,
    output logic V_mnt,
    output logic N
);
    float_16_adder adder (
        .a(a), 
        .b(b), 
        .sum(result), 
        .V_exp(V_exp), 
        .V_mnt(V_mnt), 
        .N(N)
    );
endmodule
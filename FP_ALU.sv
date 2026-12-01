module FP_ALU (
    input  logic [15:0] a,
    input  logic [15:0] b,
    input  logic        is_mul,   // 0 = ADD, 1 = MUL
    output logic [15:0] result,
    output logic        V,        // Настоящее переполнение (Infinity/NaN)
    output logic        N         // Ноль
);
    // Внутренние провода для сумматора
    logic [15:0] add_res;
    logic add_V, add_N;
    
    // Внутренние провода для умножителя
    logic [15:0] mul_res;
    logic mul_V, mul_N;

    // 1. Сумматор
    float_16_adder adder (
       .a(a), 
       .b(b), 
       .sum(add_res), 
       .V_exp(add_V), 
       .V_mnt(),     // <-- Флаг переполнения мантиссы нам снаружи не нужен
       .N(add_N)
    );
	 
    // 2. Умножитель
	float_16_multiplicator multiplicator (
		.a(a),
		.b(b),
		.c(mul_res), // <-- Подключаем к правильному проводу
		.N(mul_N),	
		.V(mul_V)		
    );
	 
    // 3. Выходной мультиплексор
    assign result = is_mul ? mul_res : add_res;
    assign V      = is_mul ? mul_V   : add_V;
    assign N      = is_mul ? mul_N   : add_N;
	 
endmodule
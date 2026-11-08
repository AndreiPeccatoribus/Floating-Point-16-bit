/* непосредственно сумматор, на вход принимает два числа, на выход даёт ответ */ 
module float_16_adder (
	input logic [15:0] a,
	input logic [15:0] b,
	
	output logic [15:0] sum,
	
	output logic V,		// переполнение экспоненты
	output logic V_m, 	// переполнение мантиссы [Если только V, то считать это NaN, если V и V_m, то это Infinity]
	output logic N 		// aught!
);
	// сравниваем знаки
	logic do_subtract;
	assign do_subtract = a[15] ^ b[15]; // 1, если знаки разные
	
	// сравниваем экспонентов
	logic [1:0] sign;
	logic [4:0] shift_amount;
	exp_comparator cmp_exp (
		.exp_1(a[14:10]),
		.exp_2(b[14:10]),
		.step_wid(shift_amount),
		.sign(sign)
	);
	
	// надо ещё сравнит мантиссы на случай, когда при вычитании равные экспоненты
	logic [1:0] sign_mnt; // аналогично 10 2>1, 00 2<1, 01 2=1
	mnt_comparator cmp_mnt (
		.mnt_1(a[9:0]),
		.mnt_2(b[9:0]),
		.sign(sign_mnt)
	);
	logic b_is_bigger;
	assign b_is_bigger = sign[1] | (sign[0] & sign_mnt[1]);
	
	// сдвигаем мантиссы
	/////// ВАЖНОЕ ПРАВИЛО //////////
	// 10: (b) exp_2 > (a) exp_1,  //
	// 00: (b) exp_2 < (a) exp_1,  //
	// 01: (b) exp_2 = (a) exp_1   //
	/////////////////////////////////
	logic [10:0] mnt_small_unshifted;	// число, кторое сейчас будем сдвигать
	assign mnt_small_unshifted = ({11{b_is_bigger}} & {1'b1, a[9:0]}) | ({11{~b_is_bigger}} & {1'b1, b[9:0]}); 	// сдвигаем мантиссу a если её экспонента меньше экспоненты b
	logic [10:0] mnt_small_shifted;	// сдвинутое число
	shifter shiffy (
		.argument(mnt_small_unshifted),
		.step_wid(shift_amount),	
		.response(mnt_small_shifted)
	);
	
	logic [4:0] common_exp; // общая экспонента
	assign common_exp = ({5{~b_is_bigger}} & a[14:10]) | ({5{b_is_bigger}} & b[14:10]); 
	
	logic cin_mnt;
	logic res_sign;
	logic [10:0] mnt_1; // мантисса большего числа
	logic [10:0] mnt_2; // скорректированная (под вычитаение если оно есть) мантисса
	logic [10:0] sum_mnt;
	
	assign res_sign = (~b_is_bigger & a[15]) | (b_is_bigger & b[15]); 
	assign mnt_1 = ({11{~b_is_bigger}} & {1'b1, a[9:0]}) | ({11{b_is_bigger}} & {1'b1, b[9:0]});  
	assign mnt_2 = do_subtract ? ~mnt_small_shifted : mnt_small_shifted;
	assign cin_mnt = do_subtract;
	
	mantissa_adder addreman (
		.mantissa_1(mnt_1),
		.mantissa_2(mnt_2),
		.c_in(cin_mnt),
		.summanissa(sum_mnt),
		.V(V_m)
	);
	
	logic [4:0] norm_exp;
	logic [9:0] norm_mnt;
	normalizer normalizer_mnt (
		.basic_exponent(common_exp),
		.number(sum_mnt),
		.V(V_m),
		.normalized_number(norm_mnt),
		.target_exponent(norm_exp),
		.N(N)
	);
	
	assign sum = {res_sign, norm_exp, norm_mnt};
	
	assign V = (norm_exp == 5'd31);
	
endmodule

/* пятибитный сложитель (вычитатель), используемый для экспонент */
module exp_subtractor (
	input logic [4:0] a,
	input logic [4:0] b,
	input logic sub_op, // просто флаг вычитания
	
	output [4:0] diff,
	output c_out
);

	logic [4:0] b_inv;
	logic c_in;
	logic [3:0] sum_low;
	logic c_mid;
	logic sum_high;

    b_subtractor_prep prep (
        .b(b),
        .sub_op(sub_op),
        .b_out(b_inv),
        .c_in(c_in)
    );
	
	lookahead_4_adder adder_low (
        .a(a[3:0]),
        .b(b_inv[3:0]),
        .c_in(c_in),
        .a_out(sum_low),
        .c_out(c_mid)
    );
	
	assign sum_high = a[4] ^ b_inv[4] ^ c_mid;
    assign c_out    = (a[4] & b_inv[4]) | (c_mid & (a[4] ^ b_inv[4]));

    assign diff   = {sum_high, sum_low};

endmodule

/* сравнитель экспонентов, ны выход даёт какая больше и величину сдвига вправо для мантиссы */
module exp_comparator (
	input logic [4:0] exp_1,	// первый вход
	input logic [4:0] exp_2,	// второй вход
	
	output logic [1:0] sign,	// 10 exp_2 > exp_1 , 00 <, 01 =
	output logic [4:0] step_wid	// шаг сдвига
);
	logic [4:0] diff;
	logic c_out;
	exp_subtractor sub_exp (
		.a(exp_1),
		.b(exp_2),
		.sub_op(1'b1),
		.diff(diff),
		.c_out(c_out)
	);
	
	logic [4:0] diff_is_neg;
	exp_subtractor important_negotiations (
		.a(5'b00000),
		.b(diff),
		.sub_op(1'b1),
		.diff(diff_is_neg),
		.c_out()
	);
	
	assign sign[0] = (diff == 5'b00000);
	assign sign[1] = ~c_out;
	
	assign step_wid = ({5{c_out}} & diff) | ({5{~c_out}} & diff_is_neg);
endmodule

/* сравнитель мантисс */
module mnt_comparator (
	input logic [9:0] mnt_1,
	input logic [9:0] mnt_2,
	
	output logic [1:0] sign // 10: m2>m1, 01: m2<m1, 00 m2<m1
);
	assign sign[0] = (mnt_1 == mnt_2);
	assign sign[1] = (mnt_2 > mnt_1);
endmodule

/* сдвиг мантисов по разности экспонентов */
module shifter ( 
	input logic [10:0] argument, 	// сам аргумент
	input logic [4:0] step_wid,		// ширина шага сдвига
	
	output logic [10:0] response	// сдвинутый аргумент
);
	always_comb begin
		case (step_wid)
			5'd0:
				response = argument;
			5'd1: 
				response = {1'd0, argument[10:1]};
			5'd2:
				response = {2'd0, argument[10:2]};
			5'd3:
				response = {3'd0, argument[10:3]};
			5'd4:
				response = {4'd0, argument[10:4]};
			5'd5:
				response = {5'd0, argument[10:5]};
			5'd6:
				response = {6'd0, argument[10:6]};
			5'd7:
				response = {7'd0, argument[10:7]};
			5'd8:
				response = {8'd0, argument[10:8]};
			5'd9:
				response = {9'd0, argument[10:9]};
			5'd10:
				response = {10'd0, argument[10]}; 	// если сдвиг на 10, то оставляем только самый первый бит
			default:
				response = {11'd0};  				// если сдвига нет, то не сдвигает
		endcase
	end
endmodule

module mantissa_adder (
	input [10:0] mantissa_1,
	input [10:0] mantissa_2,
	input c_in,
	
	output [10:0] summanissa,
	output V
);
	logic c_low;
	logic [3:0] sum_low;
	lookahead_4_adder lower_4_bits (
		.a(mantissa_1[3:0]),
        .b(mantissa_2[3:0]),
        .c_in(c_in),
        .a_out(sum_low),
        .c_out(c_low)
	);
	logic c_mid;
	logic [3:0] sum_med;
	lookahead_4_adder median_4_bits (
		.a(mantissa_1[7:4]),
        .b(mantissa_2[7:4]),
        .c_in(c_low),
        .a_out(sum_med),
        .c_out(c_mid)
	);
	logic [3:0] sum_high;
	lookahead_4_adder higher_4_bits (
		.a({1'b0, mantissa_1[10:8]}),
        .b({1'b0, mantissa_2[10:8]}),
        .c_in(c_mid),
        .a_out(sum_high),
        .c_out()
	);
	assign V = sum_high[3];
	assign summanissa = {sum_high[2:0], sum_med, sum_low};

endmodule

module normalizer (
	input logic [4:0] basic_exponent,
	input logic [10:0] number,
	input logic V,
	
	output logic [9:0] normalized_number,
	output logic [4:0] target_exponent,
	output logic N
);
	logic [11:0] full_number;
	assign full_number = {V, number};
	
	logic [7:0] seeker_8;
	logic [3:0] seeker_4;
	logic [1:0] seeker_2;
	logic [3:0] exact_position;
	logic [2:0] positioner;
	logic [3:0] shift_left_amt;
	logic [11:0] shifted_full;
	
	always_comb begin
		normalized_number = 10'd0;
		target_exponent = basic_exponent;
		N = 1'b0;
		if (full_number == 12'd0) begin
			N = 1'b1;
			target_exponent = 5'd0;
		end else if (V) begin // увеличиваем экспоненту
			normalized_number = full_number[10:1]; 
			target_exponent = basic_exponent + 1; // да, это порождает синтезированный сумматор, но в always_comb нельзя засунуть свой модуль		
		end else begin // уменьшаем экспоненту
			// отсюда начинается САМОЕ ИНТЕРЕСНОЕ
			if (number[10] == 1'b1) begin
				exact_position = 4'd10;
			end else if (number[9] == 1'b1) begin
				exact_position = 4'd9;
			end else if (number[8] == 1'b1) begin
				exact_position = 4'd8;
			end else begin
				seeker_8 = number[7:0];
				if (seeker_8[7:4] == 4'b0) begin
					seeker_4 = seeker_8[3:0];
					positioner[2] = 1'b0; // адрес явно меньше 4
				end else begin
					seeker_4 = seeker_8[7:4];
					positioner[2] = 1'b1; // адрес явно больше 4
				end
					
				if (seeker_4[3:2] == 2'b00) begin
					seeker_2 = seeker_4[1:0];
					positioner[1] = 1'b0; // + подадрес явно меньше 2
				end else begin
					seeker_2 = seeker_4[3:2];
					positioner[1] = 1'b1; // + подадрес явно больше 2
				end
					
				if (seeker_2[1] == 1'b1) begin
					positioner[0] = 1'b1; // ++ подподадрес 1
				end else if (seeker_2[0] == 1'b1) begin
					positioner[0] = 1'b0; // ++ подподадрес 0
				end
				exact_position = {1'b0, positioner};
			end
			// а здесь ОНО заканчивается (тем, что мы наши, где же всё таки эта единица)
			shift_left_amt = 4'd10 - exact_position; // это ужасно, но потом можно вынести за always_comb и сделать модулем, как положено
			shifted_full = {1'b0, number} << shift_left_amt;
			normalized_number = shifted_full[10:1];
			target_exponent = basic_exponent - shift_left_amt;
		end
	end
endmodule
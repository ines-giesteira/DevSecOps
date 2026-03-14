package basic_demo;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.*;

class AppTest {

    @Test
    void randomTest(){
        int expected = 2;

        int result = 1+1;

        assertEquals(expected,result);
    }

}